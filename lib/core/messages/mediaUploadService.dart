import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:video_compress/video_compress.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:kumaanime/core/app/appsScriptClient.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/core/social/imageCompressor.dart';

enum ChatMediaKind { image, video, audio, document }

extension ChatMediaLimits on ChatMediaKind {
  int get maxBytes {
    switch (this) {
      case ChatMediaKind.image:
        return 5 * 1024 * 1024;
      case ChatMediaKind.video:
        return 50 * 1024 * 1024;
      case ChatMediaKind.audio:
        return 10 * 1024 * 1024;
      case ChatMediaKind.document:
        return 20 * 1024 * 1024;
    }
  }

  String get folder {
    switch (this) {
      case ChatMediaKind.image:
        return 'img';
      case ChatMediaKind.video:
        return 'vid';
      case ChatMediaKind.audio:
        return 'aud';
      case ChatMediaKind.document:
        return 'doc';
    }
  }
}

class MediaUploadResult {
  final String? url;
  final String? code;
  final String? detail;

  const MediaUploadResult.success(String this.url) : code = null, detail = null;

  const MediaUploadResult.failure(String this.code, [this.detail]) : url = null;

  bool get ok => url != null;

  String get summary =>
      detail == null || detail!.isEmpty ? (code ?? '') : '$code: $detail';
}

class MediaUploadService {
  MediaUploadService._();

  static String _contentTypeFor(ChatMediaKind kind, String path) {
    final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '';
    switch (kind) {
      case ChatMediaKind.image:
        return 'image/jpeg';
      case ChatMediaKind.video:
        switch (ext) {
          case 'mov':
            return 'video/quicktime';
          case 'webm':
            return 'video/webm';
          case 'mkv':
            return 'video/x-matroska';
          default:
            return 'video/mp4';
        }
      case ChatMediaKind.audio:
        switch (ext) {
          case 'mp3':
            return 'audio/mpeg';
          case 'aac':
            return 'audio/aac';
          case 'opus':
          case 'ogg':
            return 'audio/ogg';
          case 'wav':
            return 'audio/wav';
          default:
            return 'audio/mp4';
        }
      case ChatMediaKind.document:
        return _documentContentType(ext);
    }
  }

  static const Map<String, String> _documentTypes = {
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'srt': 'text/plain',
    'ass': 'text/plain',
    'json': 'application/json',
    'csv': 'text/csv',
    'zip': 'application/zip',
    'rar': 'application/vnd.rar',
    '7z': 'application/x-7z-compressed',
    'apk': 'application/vnd.android.package-archive',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'mp3': 'audio/mpeg',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif': 'image/gif',
  };

  static String _documentContentType(String ext) =>
      _documentTypes[ext] ?? 'application/octet-stream';

  static String _extensionFor(ChatMediaKind kind, String path) {
    final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '';
    switch (kind) {
      case ChatMediaKind.image:
        return 'jpg';
      case ChatMediaKind.video:
        return ext.isEmpty ? 'mp4' : ext;
      case ChatMediaKind.audio:
        return ext.isEmpty ? 'm4a' : ext;
      case ChatMediaKind.document:
        return ext.isEmpty ? 'bin' : ext;
    }
  }

  static Future<Uint8List?> _imageBytes(String localPath) async {
    try {
      final compressed = await ImageCompressor.compressUnder2MB(localPath);
      if (compressed != null) return compressed;
    } catch (err) {
      Logs.messages.log("compression unavailable, using raw file: $err");
    }
    final file = File(localPath);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  static Future<SupportUpload> uploadSupport(
    String conversationId,
    String localPath, {
    required String clientUploadId,
    required ChatMediaKind kind,
    String? fileName,
  }) async {
    if (conversationId.isEmpty || clientUploadId.isEmpty) {
      throw const SupportChatException('invalid-argument', 'invalid_upload');
    }
    final file = File(localPath);
    Uint8List bytes;
    try {
      if (!await file.exists()) {
        throw const SupportChatException('not-found', 'file_missing');
      }
      if (kind != ChatMediaKind.image && await file.length() > kind.maxBytes) {
        throw const SupportChatException('invalid-argument', 'file_too_large');
      }
      final prepared = kind == ChatMediaKind.image
          ? await _imageBytes(localPath)
          : await file.readAsBytes();
      if (prepared == null || prepared.isEmpty) {
        throw const SupportChatException('invalid-argument', 'empty_file');
      }
      bytes = prepared;
    } on SupportChatException {
      rethrow;
    } catch (error) {
      throw SupportChatException('unavailable', 'file_read_failed: $error');
    }
    if (bytes.length > kind.maxBytes) {
      throw const SupportChatException('invalid-argument', 'file_too_large');
    }

    var name = (fileName ?? localPath.replaceAll('\\', '/').split('/').last)
        .trim();
    var mimeType = _contentTypeFor(kind, name);
    if (kind == ChatMediaKind.image) {
      final (mime, extension) = _supportImageFormat(bytes);
      mimeType = mime;
      final dot = name.lastIndexOf('.');
      name = '${dot > 0 ? name.substring(0, dot) : name}.$extension';
    } else if (kind == ChatMediaKind.audio &&
        name.toLowerCase().endsWith('.mp3')) {
      mimeType = 'audio/mpeg';
    }
    return SupportChatService.instance.upload(
      conversationId,
      clientUploadId: clientUploadId,
      type: switch (kind) {
        ChatMediaKind.image => MessageType.image,
        ChatMediaKind.video => MessageType.video,
        ChatMediaKind.audio => MessageType.audio,
        ChatMediaKind.document => MessageType.file,
      },
      name: name,
      mimeType: mimeType,
      data: base64Encode(bytes),
    );
  }

  static (String, String) _supportImageFormat(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return ('image/jpeg', 'jpg');
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47) {
      return ('image/png', 'png');
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return ('image/gif', 'gif');
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return ('image/webp', 'webp');
    }
    throw const SupportChatException('invalid-argument', 'unsupported_image');
  }

  /// Byte ranges are half-open. Only parts acknowledged by the provider may
  /// be skipped when resuming, never bytes merely written to a socket.
  static const multipartSize = 5 * 1024 * 1024;

  static Iterable<({int start, int end})> uploadRanges(
    int size, {
    int acknowledged = 0,
  }) sync* {
    if (size <= 0 ||
        acknowledged < 0 ||
        acknowledged > (size + multipartSize - 1) ~/ multipartSize) {
      throw ArgumentError('invalid_upload_range');
    }
    for (
      var offset = acknowledged * multipartSize;
      offset < size;
      offset += multipartSize
    ) {
      yield (start: offset, end: (offset + multipartSize).clamp(offset, size));
    }
  }

  static Future<MediaUploadResult> upload(
    String convId,
    String localPath, {
    ChatMediaKind kind = ChatMediaKind.image,
    bool original = false,
    void Function(double)? onProgress,
    Future<void>? cancel,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const MediaUploadResult.failure('no-auth');
    if (convId.isEmpty)
      return const MediaUploadResult.failure('no-conversation');
    final transfer = _UploadTransfer(uid, onProgress);
    if (cancel != null)
      unawaited(
        cancel.then(
          (_) => transfer.cancel(),
          onError: (Object _) => transfer.cancel(),
        ),
      );
    File? temporary;
    try {
      var file = File(localPath);
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file)
        return const MediaUploadResult.failure('file-missing');
      if (stat.size == 0) return const MediaUploadResult.failure('empty-file');
      if (transfer.cancelled) return _cancelled;
      final settings = NChatSettings.instance;
      if (kind == ChatMediaKind.video &&
          !original &&
          (Platform.isAndroid || Platform.isIOS)) {
        final quality = settings.number('videoUploadQuality', room: convId);
        final low = settings.flag('lowBandwidth') || settings.flag('dataSaver');
        final result = await transfer.compress(
          file.path,
          quality == 1 || low
              ? VideoQuality.LowQuality
              : quality == 2
              ? VideoQuality.HighestQuality
              : VideoQuality.MediumQuality,
        );
        if (result != null && result.path != file.path) {
          temporary = result;
          final length = await result.length();
          if (length > 0 && length < stat.size) file = result;
        }
      }
      if (transfer.cancelled) return _cancelled;
      final image = kind == ChatMediaKind.image;
      final compress =
          image && !original && !localPath.toLowerCase().endsWith('.gif');
      if (compress && stat.size > ImageCompressor.maxSourceBytes ||
          !compress && await file.length() > kind.maxBytes) {
        return const MediaUploadResult.failure('too-large');
      }
      final bytes = compress ? await _imageBytes(localPath) : null;
      final source = bytes != null
          ? _UploadSource.bytes(bytes)
          : _UploadSource.file(file, await file.length());
      if (source.length > kind.maxBytes)
        return const MediaUploadResult.failure('too-large');
      if (source.length == 0)
        return const MediaUploadResult.failure('empty-file');
      if (transfer.cancelled) return _cancelled;
      final (mime, extension) = image
          ? _chatImageFormat(
              bytes ??
                  Uint8List.fromList(
                    await file.openRead(0, source.length.clamp(0, 12)).first,
                  ),
            )
          : (_contentTypeFor(kind, file.path), _extensionFor(kind, file.path));
      final fileName = '${DateTime.now().microsecondsSinceEpoch}.$extension';
      var result = await _uploadUploadcare(
        source,
        fileName: fileName,
        convId: convId,
        kind: kind,
        transfer: transfer,
        contentType: mime,
      );
      if (!transfer.cancelled && !result.ok) {
        result = await _uploadCloudinary(
          source,
          fileName: fileName,
          contentType: mime,
          kind: kind,
          convId: convId,
          transfer: transfer,
        );
      }
      if (!transfer.cancelled && !result.ok) {
        result = await _uploadDriveFallback(
          source,
          fileName: fileName,
          contentType: mime,
          kind: kind,
          convId: convId,
          transfer: transfer,
        );
      }
      if (transfer.cancelled) return _cancelled;
      if (!result.ok)
        return MediaUploadResult.failure('media-upload-failed', result.code);
      transfer.finish();
      return result;
    } on SupportChatException {
      return const MediaUploadResult.failure('unsupported_image');
    } on FileSystemException {
      return transfer.cancelled
          ? _cancelled
          : const MediaUploadResult.failure('read-failed');
    } finally {
      transfer.close();
      if (temporary != null) {
        try {
          await temporary.delete();
        } on FileSystemException catch (error) {
          Logs.messages.log(
            'Video cleanup failed: ${error.osError?.errorCode}',
          );
        }
      }
    }
  }

  static (String, String) _chatImageFormat(Uint8List bytes) {
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      switch (String.fromCharCodes(bytes, 8, 12)) {
        case 'heic' || 'heix':
          return ('image/heic', 'heic');
        case 'mif1' || 'msf1':
          return ('image/heif', 'heif');
        case 'avif' || 'avis':
          return ('image/avif', 'avif');
      }
    }
    return _supportImageFormat(bytes);
  }

  static const _cancelled = MediaUploadResult.failure('cancelled');
  static final _uploadId = RegExp(
    r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$',
  );

  static Future<MediaUploadResult> _uploadUploadcare(
    _UploadSource source, {
    _UploadTransfer? transfer,
    String contentType = 'image/jpeg',
    required String fileName,
    required ChatMediaKind kind,
    required String convId,
  }) async {
    final publicKey = RuntimeKeys.uploadcarePublicKey;
    if (publicKey.isEmpty) {
      return const MediaUploadResult.failure('uploadcare-not-configured');
    }
    try {
      if (transfer != null && source.length > 10 * 1024 * 1024) {
        final id = await transfer.multipart(
          source,
          publicKey,
          fileName,
          contentType,
          convId,
        );
        if (id != null) {
          final url = 'https://ucarecdn.com/$id/';
          if (await _cdnFileAvailable(url, transfer))
            return MediaUploadResult.success(url);
        }
        return const MediaUploadResult.failure('multipart-failed');
      }
      final request =
          http.MultipartRequest(
              'POST',
              Uri.parse('https://upload.uploadcare.com/base/'),
            )
            ..fields['UPLOADCARE_PUB_KEY'] = publicKey
            ..fields['UPLOADCARE_STORE'] = '1'
            ..fields['folder'] = 'chat_media/$convId/${kind.folder}'
            ..files.add(source.part(fileName, contentType));
      final response = await _send(request, transfer);
      final bodyText = response.body;
      final body = jsonDecode(bodyText);
      if (response.statusCode < 200 || response.statusCode > 299) {
        return MediaUploadResult.failure(
          'uploadcare-${response.statusCode}',
          body is Map ? body['detail']?.toString() : bodyText,
        );
      }
      final uuid = body is Map ? body['file']?.toString() : null;
      if (uuid == null || !_uploadId.hasMatch(uuid)) {
        return const MediaUploadResult.failure('uploadcare-no-file');
      }
      final url = 'https://ucarecdn.com/$uuid/';
      if (!await _cdnFileAvailable(url, transfer)) {
        return const MediaUploadResult.failure(
          'uploadcare-cdn-404',
          'file tidak tersedia di CDN',
        );
      }
      return MediaUploadResult.success(url);
    } catch (err) {
      Logs.messages.log('Uploadcare upload failed: ${err.runtimeType}');
      return const MediaUploadResult.failure('uploadcare-failed');
    }
  }

  static Future<http.Response> _send(
    http.BaseRequest request,
    _UploadTransfer? transfer,
  ) async {
    try {
      final response =
          await (transfer == null ? request.send() : transfer.send(request))
              .timeout(const Duration(minutes: 2));
      return await http.Response.fromStream(response)
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      transfer?.abortRequest();
      rethrow;
    }
  }

  static Future<bool> _cdnFileAvailable(
    String url,
    _UploadTransfer? transfer,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (transfer?.cancelled == true) return false;
      try {
        final uri = Uri.parse(url);
        final response = await (transfer?.head(uri) ?? http.head(uri)).timeout(
          const Duration(seconds: 4),
        );
        if (response.statusCode >= 200 && response.statusCode < 300) {
          return true;
        }
      } catch (err) {
        Logs.messages.log("uploadcare CDN check failed: $err");
      }
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    return false;
  }

  static Future<MediaUploadResult> _uploadCloudinary(
    _UploadSource source, {
    _UploadTransfer? transfer,
    required String fileName,
    required String contentType,
    required ChatMediaKind kind,
    required String convId,
  }) async {
    final cloudName = RuntimeKeys.cloudinaryCloudName;
    final preset = RuntimeKeys.cloudinaryUploadPreset;
    if (cloudName.isEmpty || preset.isEmpty) {
      return const MediaUploadResult.failure('cloudinary-not-configured');
    }
    try {
      final resourceType = switch (kind) {
        ChatMediaKind.image => 'image',
        ChatMediaKind.document => 'raw',
        _ => 'video',
      };
      final request =
          http.MultipartRequest(
              'POST',
              Uri.parse(
                'https://api.cloudinary.com/v1_1/$cloudName/$resourceType/upload',
              ),
            )
            ..fields['upload_preset'] = preset
            ..fields['folder'] = 'chat_media/$convId/${kind.folder}'
            ..files.add(source.part(fileName, contentType));
      final response = await _send(request, transfer);
      final body = jsonDecode(response.body);
      if (response.statusCode < 200 || response.statusCode > 299) {
        return MediaUploadResult.failure(
          'cloudinary-${response.statusCode}',
          body is Map ? body['error']?.toString() : null,
        );
      }
      final url = body is Map ? body['secure_url']?.toString() : null;
      return url == null || !_validResult(url)
          ? const MediaUploadResult.failure('cloudinary-no-url')
          : MediaUploadResult.success(url);
    } catch (err) {
      Logs.messages.log("cloudinary upload failed: $err");
      return MediaUploadResult.failure('cloudinary-failed', err.toString());
    }
  }

  static Future<MediaUploadResult> _uploadDriveFallback(
    _UploadSource source, {
    _UploadTransfer? transfer,
    required String fileName,
    required String contentType,
    required ChatMediaKind kind,
    required String convId,
  }) async {
    final endpoint = RuntimeKeys.driveUploadUrl;
    final token = RuntimeKeys.driveUploadToken;
    if (endpoint.isEmpty || token.isEmpty) {
      return const MediaUploadResult.failure('drive-not-configured');
    }

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (transfer?.cancelled == true) return _cancelled;
      final data = await source.stream().transform(base64.encoder).join();
      if (transfer?.cancelled == true) return _cancelled;
      final response = await AppsScriptClient.postJson(
        endpoint,
        {
          'token': token,
          'idToken': idToken,
          'name': fileName,
          'mimeType': contentType,
          'folder': convId == 'avatars'
              ? 'avatars'
              : 'chat_media/$convId/${kind.folder}',
          'data': data,
        },
        timeout: const Duration(seconds: 60),
        client: transfer,
      );
      final raw = response.body.trim();
      Map<String, dynamic>? body;
      try {
        final decoded = raw.isEmpty ? null : jsonDecode(raw);
        if (decoded is Map) body = Map<String, dynamic>.from(decoded);
      } catch (_) {}
      if (response.statusCode < 200 || response.statusCode > 299) {
        return MediaUploadResult.failure(
          'drive-${response.statusCode}',
          body?['error']?.toString() ?? raw,
        );
      }
      final url = body?['url']?.toString();
      if (url == null || !_validResult(url)) {
        return const MediaUploadResult.failure('drive-no-url');
      }
      return MediaUploadResult.success(url);
    } catch (error) {
      Logs.messages.log('drive upload failed: $error');
      return MediaUploadResult.failure('drive-failed', error.toString());
    }
  }

  static bool _validResult(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        uri.port == 443;
  }

  static Future<String?> uploadChatImage(
    String convId,
    String localPath,
  ) async {
    final result = await upload(convId, localPath);
    return result.url;
  }

  static Future<MediaUploadResult> uploadAvatar(String localPath) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const MediaUploadResult.failure('no-auth', 'belum masuk');
    }

    Uint8List bytes;
    try {
      final prepared = await _imageBytes(localPath);
      if (prepared == null) {
        return const MediaUploadResult.failure(
          'file-missing',
          'berkas tidak ditemukan',
        );
      }
      bytes = prepared;
    } catch (err) {
      Logs.app.log("avatar read failed: $err");
      return MediaUploadResult.failure('read-failed', err.toString());
    }

    if (bytes.length >= 2 * 1024 * 1024) {
      return const MediaUploadResult.failure('too-large', 'batas 2MB');
    }

    final fileName = '${user.uid}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final source = _UploadSource.bytes(bytes);
    final uploadcareResult = await _uploadUploadcare(
      source,
      fileName: fileName,
      kind: ChatMediaKind.image,
      convId: 'avatars',
    );
    if (uploadcareResult.ok) return uploadcareResult;

    final cloudinaryResult = await _uploadCloudinary(
      source,
      fileName: fileName,
      contentType: 'image/jpeg',
      kind: ChatMediaKind.image,
      convId: 'avatars',
    );
    if (cloudinaryResult.ok) return cloudinaryResult;

    final driveResult = await _uploadDriveFallback(
      source,
      fileName: fileName,
      contentType: 'image/jpeg',
      kind: ChatMediaKind.image,
      convId: 'avatars',
    );
    if (driveResult.ok) return driveResult;
    Logs.app.log(
      'avatar upload failed: ${cloudinaryResult.summary}; ${driveResult.summary}',
    );
    return MediaUploadResult.failure(
      'avatar-upload-failed',
      '${cloudinaryResult.detail ?? cloudinaryResult.code}; '
          '${driveResult.detail ?? driveResult.code}',
    );
  }
}

final class _UploadSource {
  _UploadSource.file(File file, this.length) : stream = file.openRead;
  _UploadSource.bytes(Uint8List bytes)
    : length = bytes.length,
      stream = (([int start = 0, int? end]) async* {
        final limit = end ?? bytes.length;
        const chunk = 64 * 1024;
        for (var offset = start; offset < limit; offset += chunk) {
          yield Uint8List.sublistView(
            bytes,
            offset,
            (offset + chunk).clamp(offset, limit),
          );
        }
      });

  final int length;
  final Stream<List<int>> Function([int start, int? end]) stream;

  http.MultipartFile part(String name, String mime) => http.MultipartFile(
    'file',
    stream(),
    length,
    filename: name,
    contentType: MediaType.parse(mime),
  );
}

final class _BodyRequest extends http.BaseRequest with http.Abortable {
  _BodyRequest(
    super.method,
    super.url,
    this.body,
    int length, {
    this.abortTrigger,
  }) {
    contentLength = length;
  }

  final Stream<List<int>> body;
  @override
  final Future<void>? abortTrigger;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(body);
  }
}

final class _MultipartSession {
  _MultipartSession(this.id, this.parts);
  final String id;
  final List<Uri> parts;
  final started = DateTime.now();
  int completed = 0;
  bool active = false;
}

/// One owner for every request belonging to an upload, including redirects,
/// CDN availability checks and fallbacks. Completion is reported only after
/// the remote service has acknowledged the object.
final class _UploadTransfer extends http.BaseClient {
  _UploadTransfer(this.uid, this.onProgress);
  final String uid;
  void Function(double)? onProgress;
  final _client = http.Client();
  bool _closed = false;
  bool _encoding = false;
  double _last = -1;
  static Future<void> _encodingQueue = Future.value();
  static const _partSize = MediaUploadService.multipartSize;
  Completer<void>? _abort;

  void abortRequest() {
    final signal = _abort;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  static final _sessions = <String, _MultipartSession>{};

  bool get cancelled =>
      _closed || FirebaseAuth.instance.currentUser?.uid != uid;

  void cancel() {
    if (_closed) return;
    if (_encoding) unawaited(_stopEncoding());
    close();
  }

  Future<void> _stopEncoding() async {
    try {
      await VideoCompress.cancelCompression();
    } on Exception catch (error) {
      Logs.messages.log('Video encoder cancellation: ${error.runtimeType}');
    }
  }

  Future<File?> compress(String path, VideoQuality quality) async {
    // The native compressor only supports one task at a time.
    final previous = _encodingQueue;
    final done = Completer<void>();
    _encodingQueue = done.future;
    await previous;
    try {
      if (cancelled) return null;
      _encoding = true;
      final result = await VideoCompress.compressVideo(
        path,
        quality: quality,
        deleteOrigin: false,
      );
      return result?.file;
    } on Exception catch (error) {
      Logs.messages.log('Video compression unavailable: ${error.runtimeType}');
      return null;
    } on StateError {
      if (!VideoCompress.isCompressing) rethrow;
      return null;
    } finally {
      _encoding = false;
      done.complete();
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    abortRequest();
    onProgress = null;
    _client.close();
  }

  void finish() => onProgress?.call(1);

  void _report(int sent, int total) {
    if (total <= 0) return;
    final value = (sent / total).clamp(0.0, .99);
    if (value - _last < .005) return;
    _last = value;
    onProgress?.call(value);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _send(request);

  Future<http.StreamedResponse> _send(
    http.BaseRequest request, {
    int offset = 0,
    int? size,
  }) async {
    if (cancelled) throw http.ClientException('cancelled');
    final length = request.contentLength;
    if (length == null || length == 0) return _client.send(request);
    var sent = offset;
    final data = request.finalize().map((chunk) {
      if (cancelled) throw http.ClientException('cancelled');
      sent += chunk.length;
      NChatUsage.instance.transfer(
        uid,
        up: chunk.length,
        kind: TrafficKind.media,
      );
      if (request.url.host != 'upload.uploadcare.com' ||
          !request.url.path.startsWith('/multipart/')) {
        _report(sent, size ?? length);
      }
      return chunk;
    });
    final abort = _abort = Completer<void>();
    final body =
        _BodyRequest(
            request.method,
            request.url,
            data,
            length,
            abortTrigger: abort.future,
          )
          ..followRedirects = request.followRedirects
          ..headers.addAll(request.headers);
    return _client.send(body);
  }

  Future<Map?> _form(String action, Map<String, String> fields) async {
    if (cancelled) return null;
    final request = http.MultipartRequest(
      'POST',
      Uri.https('upload.uploadcare.com', '/multipart/$action/'),
    )..fields.addAll(fields);
    final response = await MediaUploadService._send(request, this);
    if (response.statusCode != 200) return null;
    final body = jsonDecode(response.body);
    return body is Map ? body : null;
  }

  Future<String?> multipart(
    _UploadSource source,
    String key,
    String name,
    String mime,
    String room,
  ) async {
    // Only reuse acknowledged parts of the exact same bytes, account and
    // destination. Presigned URLs never leave memory or enter logs.
    final digest = await sha256
        .bind(
          source.stream().map((chunk) {
            if (cancelled) throw http.ClientException('cancelled');
            return chunk;
          }),
        )
        .first;
    if (cancelled) return null;
    final cacheKey = jsonEncode([uid, room, mime, digest.toString()]);
    _sessions.removeWhere(
      (_, value) =>
          !value.active &&
          DateTime.now().difference(value.started) >
              const Duration(minutes: 45),
    );
    var session = _sessions[cacheKey];
    if (session == null || session.active) {
      final body = await _form('start', {
        'UPLOADCARE_PUB_KEY': key,
        'UPLOADCARE_STORE': '1',
        'filename': name,
        'size': '${source.length}',
        'part_size': '$_partSize',
        'content_type': mime,
      });
      final id = body?['uuid'];
      final parts = body?['parts'];
      if (id is! String ||
          !MediaUploadService._uploadId.hasMatch(id) ||
          parts is! List ||
          parts.length != (source.length + _partSize - 1) ~/ _partSize)
        return null;
      final urls = <Uri>[];
      for (final part in parts) {
        final uri = Uri.tryParse('$part');
        if (uri == null ||
            uri.scheme != 'https' ||
            !uri.host.endsWith('.amazonaws.com') ||
            uri.userInfo.isNotEmpty)
          return null;
        urls.add(uri);
      }
      session = _MultipartSession(id, urls);
      if (_sessions.length >= 16) _sessions.remove(_sessions.keys.first);
      _sessions[cacheKey] = session;
    }
    session.active = true;
    try {
      for (final range in MediaUploadService.uploadRanges(
        source.length,
        acknowledged: session.completed,
      )) {
        if (cancelled) return null;
        final (:start, :end) = range;
        final request =
            _BodyRequest(
                'PUT',
                session.parts[session.completed],
                source.stream(start, end),
                end - start,
              )
              ..followRedirects = false
              ..headers['Content-Type'] = mime;
        final http.StreamedResponse response;
        try {
          response = await _send(
            request,
            offset: start,
            size: source.length,
          ).timeout(const Duration(minutes: 2));
          await response.stream.drain<void>().timeout(
            const Duration(seconds: 20),
          );
        } on TimeoutException {
          abortRequest();
          rethrow;
        }
        if (response.statusCode < 200 || response.statusCode > 299) {
          if (response.statusCode == 403 || response.statusCode == 404)
            _sessions.remove(cacheKey);
          return null;
        }
        session.completed++;
      }
      final result = await _form('complete', {
        'UPLOADCARE_PUB_KEY': key,
        'uuid': session.id,
      });
      if (result?['uuid'] != session.id || result?['size'] != source.length)
        return null;
      _sessions.remove(cacheKey);
      return session.id;
    } finally {
      session.active = false;
    }
  }
}
