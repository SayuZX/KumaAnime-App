import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const driveScope = 'https://www.googleapis.com/auth/drive.appdata';

enum BackupIssue {
  auth,
  quota,
  storage,
  connection,
  corrupt,
  locked,
  unsupported,
  account,
  paused,
  conditions,
  missing,
  busy,
}

class BackupFailure implements Exception {
  const BackupFailure(this.issue);
  final BackupIssue issue;
}

const invalidBackup = BackupFailure(BackupIssue.corrupt);
const disconnected = BackupFailure(BackupIssue.auth);
const accountChanged = BackupFailure(BackupIssue.account);

String backupScope(String owner, String googleId) => sha256
    .convert(utf8.encode(jsonEncode(['nchat-drive-1', owner, googleId])))
    .toString();

class DriveFile {
  const DriveFile(this.id, this.name, this.size, this.checksum);
  final String id, name, checksum;
  final int size;

  factory DriveFile.parse(Object? data) {
    if (data case {
      'id': String id,
      'name': String name,
      'size': String bytes,
      'sha256Checksum': String hash,
    }) {
      final size = int.tryParse(bytes);
      if (size != null &&
          size > 0 &&
          _validId.hasMatch(id) &&
          _digest.hasMatch(hash)) {
        return DriveFile(id, name, size, hash);
      }
    }
    throw invalidBackup;
  }
}

final _validId = RegExp(r'^[a-zA-Z0-9_-]{1,256}$');
final _digest = RegExp(r'^[0-9a-f]{64}$');

/// Each request carries at most one encrypted block. A partial upload can never
/// be mistaken for a valid snapshot. No token is placed in a URL or redirect.
class BackupDrive {
  BackupDrive({
    required this.owner,
    required this.googleId,
    required this.token,
    required this.check,
    this.transfer,
    this.onClose,
    Uri? endpoint,
  }) : scope = backupScope(owner, googleId),
       _endpoint = endpoint ?? Uri.https('www.googleapis.com', '/') {
    if (owner.isEmpty || googleId.isEmpty) throw accountChanged;
    if (_endpoint.scheme != 'https' &&
        InternetAddress.tryParse(_endpoint.host)?.isLoopback != true) {
      throw ArgumentError('Drive requires HTTPS');
    }
  }

  final String owner, googleId, scope;
  final Future<String> Function(bool renew) token;
  final Future<void> Function() check;
  final void Function(int up, int down)? transfer;
  final void Function()? onClose;
  final Uri _endpoint;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  static const _timeout = Duration(seconds: 45);
  static const _fields = 'id,name,size,sha256Checksum';
  static const maxObject = 4 * 1024 * 1024;

  void close() {
    onClose?.call();
    _client.close(force: true);
  }

  Future<Uint8List> _request(
    String method,
    String path, {
    Map<String, String>? query,
    List<List<int>>? body,
    String contentType = 'application/json; charset=UTF-8',
    int limit = maxObject,
    bool renew = false,
  }) async {
    await check();
    final access = await token(renew);
    final uri = _endpoint.replace(path: path, queryParameters: query);
    final request = await _client.openUrl(method, uri).timeout(_timeout);
    try {
      await check();
      request.followRedirects = false;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $access');
      var up = 0;
      if (body != null) {
        request.headers.set(HttpHeaders.contentTypeHeader, contentType);
        up = body.fold(0, (total, chunk) => total + chunk.length);
        request.contentLength = up;
        for (final chunk in body) {
          request.add(chunk);
        }
      }
      final response = await request.close().timeout(_timeout);
      final result = BytesBuilder(copy: false);
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      final max = ok ? limit : 64 * 1024;
      await for (final part in response.timeout(_timeout)) {
        if (part.length + result.length > max) throw invalidBackup;
        result.add(part);
      }
      transfer?.call(up, result.length);
      final bytes = result.takeBytes();
      if (ok) return bytes;
      final status = response.statusCode;
      if (status == 401 && !renew) {
        return await _request(
          method,
          path,
          query: query,
          body: body,
          contentType: contentType,
          limit: limit,
          renew: true,
        );
      }
      if (status == 404) {
        if (method == 'DELETE') return Uint8List(0);
        throw invalidBackup;
      }
      if (status == 403 || status == 507) {
        final reason = utf8.decode(bytes, allowMalformed: true);
        if (status == 507 || reason.contains('storageQuotaExceeded')) {
          throw const BackupFailure(BackupIssue.quota);
        }
        if (reason.contains('RateLimitExceeded') ||
            reason.contains('rateLimitExceeded')) {
          throw const BackupFailure(BackupIssue.connection);
        }
      }
      if (status == 401 || status == 403) throw disconnected;
      throw const BackupFailure(BackupIssue.connection);
    } on Object {
      request.abort();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _json(
    String method,
    String path, {
    required Map<String, String> query,
    List<List<int>>? body,
    String contentType = 'application/json; charset=UTF-8',
  }) async {
    final bytes = await _request(
      method,
      path,
      query: query,
      body: body,
      contentType: contentType,
    );
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      throw const BackupFailure(BackupIssue.connection);
    }
    throw const BackupFailure(BackupIssue.connection);
  }

  Future<int?> available() async {
    final data = await _json(
      'GET',
      '/drive/v3/about',
      query: const {'fields': 'storageQuota'},
    );
    final quota = data['storageQuota'];
    if (quota is Map) {
      if (quota['limit'] == null) return null;
      if (quota case {'limit': String capacity, 'usage': String usage}) {
        final limit = int.tryParse(capacity);
        final used = int.tryParse(usage);
        if (limit != null && used != null && limit >= 0 && used >= 0) {
          return used < limit ? limit - used : 0;
        }
      }
    }
    throw const BackupFailure(BackupIssue.connection);
  }

  Future<List<DriveFile>> list() async {
    final files = <DriveFile>[];
    final tokens = <String>{};
    String? next;
    do {
      final page = await _json(
        'GET',
        '/drive/v3/files',
        query: {
          'spaces': 'appDataFolder',
          'q': "trashed = false and name contains '$scope.'",
          'fields': 'nextPageToken,incompleteSearch,files($_fields)',
          'pageSize': '1000',
          if (next != null) 'pageToken': next,
        },
      );
      final rows = page['files'];
      final token = page['nextPageToken'];
      if (page['incompleteSearch'] == true ||
          rows is! List ||
          token != null && (token is! String || !tokens.add(token))) {
        throw const BackupFailure(BackupIssue.connection);
      }
      for (final row in rows) {
        if (row is! Map || row['name'] is! String) {
          throw const BackupFailure(BackupIssue.connection);
        }
        if ((row['name'] as String).startsWith('$scope.')) {
          files.add(DriveFile.parse(row));
        }
      }
      next = token as String?;
    } while (next != null && next.isNotEmpty);
    return files;
  }

  Future<DriveFile> create(String suffix, Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxObject) throw invalidBackup;
    final hash = sha256.convert(bytes).toString();
    final boundary = 'nchat_$hash';
    final name = '$scope.$suffix';
    final meta = jsonEncode({
      'name': name,
      'parents': ['appDataFolder'],
    });
    final result = await _json(
      'POST',
      '/upload/drive/v3/files',
      query: const {'uploadType': 'multipart', 'fields': _fields},
      contentType: 'multipart/related; boundary=$boundary',
      body: [
        utf8.encode(
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'
          '--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n',
        ),
        bytes,
        ascii.encode('\r\n--$boundary--\r\n'),
      ],
    );
    final remote = DriveFile.parse(result);
    if (remote.name != name ||
        remote.size != bytes.length ||
        remote.checksum != hash)
      throw invalidBackup;
    return remote;
  }

  String _path(DriveFile file) {
    if (!file.name.startsWith('$scope.') || !_validId.hasMatch(file.id))
      throw invalidBackup;
    return '/drive/v3/files/${file.id}';
  }

  Future<Uint8List> download(DriveFile file) async {
    if (file.size > maxObject) throw invalidBackup;
    final bytes = await _request(
      'GET',
      _path(file),
      query: const {'alt': 'media'},
      limit: file.size,
    );
    if (bytes.length != file.size ||
        sha256.convert(bytes).toString() != file.checksum)
      throw invalidBackup;
    return bytes;
  }

  Future<DriveFile> publish(DriveFile stage) async {
    if (stage.name != '$scope.s') throw invalidBackup;
    final name = '$scope.v';
    final file = DriveFile.parse(
      await _json(
        'PATCH',
        _path(stage),
        query: const {'fields': _fields},
        body: [
          utf8.encode(jsonEncode({'name': name})),
        ],
      ),
    );
    if (file.name != name ||
        stage.id != file.id ||
        stage.checksum != file.checksum ||
        stage.size != file.size) {
      throw invalidBackup;
    }
    return file;
  }

  Future<void> delete(DriveFile file) async {
    await _request('DELETE', _path(file));
  }
}
