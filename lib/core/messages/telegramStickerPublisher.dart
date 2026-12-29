import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';

enum StickerFormat { staticPng, animatedTgs, videoWebm }

class InputStickerFile {
  final File file;
  final String emoji;
  final List<String> keywords;
  final StickerFormat format;

  const InputStickerFile({
    required this.file,
    this.emoji = '😺',
    this.keywords = const [],
    this.format = StickerFormat.staticPng,
  });

  String get apiFormat {
    switch (format) {
      case StickerFormat.staticPng:
        return 'static';
      case StickerFormat.animatedTgs:
        return 'animated';
      case StickerFormat.videoWebm:
        return 'video';
    }
  }
}

class PublisherResult {
  final bool ok;
  final String? packName;
  final String? shareUrl;
  final String? error;

  const PublisherResult({required this.ok, this.packName, this.shareUrl, this.error});

  factory PublisherResult.fail(String err) => PublisherResult(ok: false, error: err);
  factory PublisherResult.success(String name) =>
      PublisherResult(ok: true, packName: name, shareUrl: 'https://t.me/addstickers/$name');
}

class TelegramStickerPublisher {
  TelegramStickerPublisher._();
  static final TelegramStickerPublisher instance = TelegramStickerPublisher._();

  String get _token => RuntimeKeys.telegramBotToken;
  bool get enabled => _token.isNotEmpty;
  String _api(String method) => 'https://api.telegram.org/bot$_token/$method';

  String _normalizePackName(String desired) {
    var v = desired.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]+'), '_');
    v = v.replaceAll(RegExp(r'_+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    if (v.isEmpty) v = 'kuma_pack';
    if (v.length > 40) v = v.substring(0, 40);
    return v;
  }

  MediaType _mediaTypeFor(File f, StickerFormat fmt) {
    final ext = f.path.split('.').last.toLowerCase();
    switch (fmt) {
      case StickerFormat.animatedTgs:
        return MediaType('application', 'x-tgsticker');
      case StickerFormat.videoWebm:
        return MediaType('video', 'webm');
      case StickerFormat.staticPng:
        if (ext == 'webp') return MediaType('image', 'webp');
        if (ext == 'jpg' || ext == 'jpeg') return MediaType('image', 'jpeg');
        return MediaType('image', 'png');
    }
  }

  String _fmtStr(StickerFormat fmt) {
    switch (fmt) {
      case StickerFormat.staticPng:
        return 'static';
      case StickerFormat.animatedTgs:
        return 'animated';
      case StickerFormat.videoWebm:
        return 'video';
    }
  }

  Map<String, dynamic> _inputStickerJson(String attachName, String emoji, List<String> kws, StickerFormat fmt) {
    return {
      'sticker': 'attach://$attachName',
      'emoji_list': [emoji.isEmpty ? '😺' : emoji],
      if (kws.isNotEmpty) 'keywords': kws,
      'format': _fmtStr(fmt),
    };
  }

  Future<PublisherResult> createPack({
    required int userId,
    required String packName,
    required String title,
    required List<InputStickerFile> stickers,
    StickerFormat packFormat = StickerFormat.staticPng,
  }) async {
    if (!enabled) return PublisherResult.fail('no-token — set TELEGRAM_BOT_TOKEN via --dart-define');
    if (userId == 0) return PublisherResult.fail('userId required (chat with bot first)');
    if (stickers.isEmpty) return PublisherResult.fail('need at least 1 sticker');
    if (stickers.length > 120) return PublisherResult.fail('max 120 stickers');

    for (final s in stickers) {
      if (!await s.file.exists()) return PublisherResult.fail('file not found: ${s.file.path}');
      final len = await s.file.length();
      if (len == 0) return PublisherResult.fail('empty file: ${s.file.path}');
    }

    final normName = _normalizePackName(packName);

    try {
      final first = stickers.first;
      const firstAttach = 'sticker0';

      var req = http.MultipartRequest('POST', Uri.parse(_api('createNewStickerSet')));
      req.fields['user_id'] = userId.toString();
      req.fields['name'] = normName;
      req.fields['title'] = title.isEmpty ? normName : title;
      req.fields['stickers'] = jsonEncode([_inputStickerJson(firstAttach, first.emoji, first.keywords, packFormat)]);
      req.fields['sticker_format'] = _fmtStr(packFormat);
      req.files.add(await http.MultipartFile.fromPath(firstAttach, first.file.path,
          contentType: _mediaTypeFor(first.file, packFormat)));

      var resp = await req.send().timeout(const Duration(seconds: 45));
      var bodyStr = await resp.stream.bytesToString();
      Map<String, dynamic> body;
      try {
        body = jsonDecode(bodyStr) as Map<String, dynamic>;
      } catch (_) {
        body = {'ok': false, 'description': bodyStr};
      }

      if (resp.statusCode != 200 || body['ok'] != true) {
        final desc = (body['description'] ?? 'http ${resp.statusCode}').toString();
        Logs.messages.log('[STICKER-PUBLISH] createNewStickerSet failed $normName: $desc');
        if (desc.toLowerCase().contains('name is already occupied')) {
          return PublisherResult.fail('pack name taken: $normName — pick another');
        }
        return PublisherResult.fail(desc);
      }

      final createdName = body['result'] is Map && body['result']['name'] != null
          ? body['result']['name'].toString()
          : normName;

      Logs.messages.log('[STICKER-PUBLISH] created $createdName (${stickers.length} total)');

      for (var i = 1; i < stickers.length; i++) {
        final s = stickers[i];
        final err = await _addOne(userId: userId, packName: createdName, sticker: s, attachName: 'sticker$i', format: packFormat);
        if (err != null) {
          Logs.messages.log('[STICKER-PUBLISH] add $i failed: $err');
          return PublisherResult(
            ok: true,
            packName: createdName,
            shareUrl: 'https://t.me/addstickers/$createdName',
            error: 'partial: $i/${stickers.length} — last error: $err',
          );
        }
      }

      return PublisherResult.success(createdName);
    } catch (e) {
      Logs.messages.log('[STICKER-PUBLISH] exception: $e');
      return PublisherResult.fail(e.toString());
    }
  }

  Future<String?> _addOne({
    required int userId,
    required String packName,
    required InputStickerFile sticker,
    required String attachName,
    required StickerFormat format,
  }) async {
    try {
      var req = http.MultipartRequest('POST', Uri.parse(_api('addStickerToSet')));
      req.fields['user_id'] = userId.toString();
      req.fields['name'] = packName;
      req.fields['sticker'] = jsonEncode(_inputStickerJson(attachName, sticker.emoji, sticker.keywords, format));
      req.fields['emojis'] = sticker.emoji.isEmpty ? '😺' : sticker.emoji;
      req.files.add(await http.MultipartFile.fromPath(attachName, sticker.file.path,
          contentType: _mediaTypeFor(sticker.file, format)));

      var resp = await req.send().timeout(const Duration(seconds: 45));
      var bodyStr = await resp.stream.bytesToString();
      Map<String, dynamic> body;
      try {
        body = jsonDecode(bodyStr) as Map<String, dynamic>;
      } catch (_) {
        body = {'ok': false, 'description': bodyStr};
      }
      if (resp.statusCode != 200 || body['ok'] != true) {
        return (body['description'] ?? 'http ${resp.statusCode}').toString();
      }
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  static StickerFormat guessFormat(File f) {
    final low = f.path.toLowerCase();
    if (low.endsWith('.tgs')) return StickerFormat.animatedTgs;
    if (low.endsWith('.webm')) return StickerFormat.videoWebm;
    return StickerFormat.staticPng;
  }

  Future<List<int>> getRecentUserIds() async {
    if (!enabled) return [];
    try {
      final res = await http
          .get(Uri.parse(_api('getUpdates')).replace(queryParameters: {'limit': '50'}))
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (body['ok'] != true) return [];
      final ids = <int>{};
      for (final upd in (body['result'] as List? ?? [])) {
        if (upd is! Map) continue;
        final msg = upd['message'] as Map?;
        final edited = upd['edited_message'] as Map?;
        final msgFrom = msg?['from'] ?? edited?['from'];
        if (msgFrom is Map && msgFrom['id'] is int) ids.add(msgFrom['id'] as int);
      }
      return ids.toList();
    } catch (e) {
      Logs.messages.log('[STICKER-PUBLISH] getUpdates failed: $e');
      return [];
    }
  }
}
