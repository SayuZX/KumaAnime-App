import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:collection/collection.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/subtitleParsers/subtitleParsers.dart';
import 'package:kumaanime/core/database/subsource/subsource.dart';
import 'package:kumaanime/models/subtitle.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart' as model;

class SubtitleService {
  final Subtitleparsers _parsers = Subtitleparsers();
  final SubSourceApi _subSourceApi = SubSourceApi();

  static const _subtitleExtensions = ['.srt', '.ass', '.ssa', '.vtt'];

  Future<List<model.Subtitle>> loadAndParseSubtitle(
    SubtitleTrack track, {
    Map<String, String>? headers,
  }) async {
    if (track.url.startsWith('subsource:')) {
      return _loadSubSourceTrack(track);
    }

    String content;
    try {
      final Map<String, String> requestHeaders = {
        'User-Agent': StreamResilience.defaultUserAgent,
        ...?headers,
      };
      final lowUrl = track.url.toLowerCase();
      if (lowUrl.contains('nekostream') || lowUrl.contains('vidtube')) {
        requestHeaders['Referer'] ??= 'https://vidtube.site/';
      } else if (lowUrl.contains('mysubsplay') || lowUrl.contains('megaplay')) {
        requestHeaders['Referer'] ??= 'https://megaplay.buzz/';
      } else if (lowUrl.contains('vid-cdn.xyz') || lowUrl.contains('anizone')) {
        requestHeaders['Referer'] ??= 'https://anizone.to/';
      }

      final response = await StreamResilience.get(
        track.url,
        headers: requestHeaders,
        timeout: const Duration(seconds: 12),
        maxAttempts: 2,
        preferDoh: false,
      );
      if (response.statusCode >= 200 && response.statusCode <= 299) {
        content = _decodeBytes(response.bodyBytes);
      } else {
        throw Exception("Server returned code ${response.statusCode}");
      }
    } on TimeoutException {
      throw Exception("API Timeout - Gagal mengambil subtitle");
    } on Exception catch (e) {
      throw Exception("Gagal mengambil subtitle: $e");
    }

    return _parseContent(content, _detectFormat(content, track.format));
  }

  Future<List<model.Subtitle>> _loadSubSourceTrack(SubtitleTrack track) async {
    final link = track.url.substring('subsource:'.length);
    final downloadUrl = await _subSourceApi.getDownloadUrl(link);
    if (downloadUrl == null) {
      throw Exception("Gagal mendapatkan link download subtitle");
    }

    final response = await StreamResilience.get(
      downloadUrl,
      timeout: const Duration(seconds: 20),
      maxAttempts: 2,
      preferDoh: false,
    );
    if (response.statusCode < 200 || response.statusCode > 299) {
      throw Exception("Server returned code ${response.statusCode}");
    }

    final bytes = response.bodyBytes;
    if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      return _parseZip(bytes);
    }

    final content = _decodeBytes(bytes);
    Logs.subtitle.log('[SUBS] Direct subtitle file downloaded');
    return _parseContent(content, _detectFormat(content, track.format));
  }

  Future<List<model.Subtitle>> _parseZip(Uint8List bytes) async {
    final zip = ZipDecoder().decodeBytes(bytes);
    for (final file in zip.files) {
      if (!file.isFile) continue;
      final name = file.name.toLowerCase();
      final ext = _subtitleExtensions
          .where((e) => name.endsWith(e))
          .firstOrNull;
      if (ext == null) continue;

      final content = _decodeBytes(Uint8List.fromList(file.content));
      Logs.subtitle.log('[SUBS] Extracted $ext subtitles');
      final subs = await _parseContent(content, ext.substring(1));
      Logs.subtitle.log("[SUBS] parsed ${subs.length} cues");
      return subs;
    }
    throw const FormatException("Tidak ada file subtitle di dalam arsip");
  }

  String _decodeBytes(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  String _detectFormat(String content, String fallback) {
    final head = content.trimLeft();
    if (head.startsWith('WEBVTT')) return 'vtt';
    if (head.startsWith('[Script Info]')) return 'ass';
    if (RegExp(r'^\d+\s*\r?\n\d{2}:\d{2}:\d{2}[,.]\d{3}').hasMatch(head)) {
      return 'srt';
    }
    return fallback;
  }

  Future<List<model.Subtitle>> _parseContent(
    String content,
    String formatName,
  ) async {
    try {
      final format = SubtitleFormat.fromName(formatName);
      switch (format) {
        case SubtitleFormat.VTT:
          return await _parsers.parseVtt(content);
        case SubtitleFormat.SRT:
          return await _parsers.parseSrt(content);
        case SubtitleFormat.ASS:
        case SubtitleFormat.SSA:
          return await _parsers.parseAss(content);
      }
    } catch (e) {
      throw FormatException("Format subtitle tidak valid atau corrupt: $e");
    }
  }
}
