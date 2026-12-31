part of 'stickerCacheService.dart';

class _Fetch {
  late final Future<CachedSticker?> future;
  final progress = <void Function(double)>[];
  int _last = -1;
  bool preview = false;

  void update(int received, int? total) {
    if (total == null || total == 0 || progress.isEmpty) return;
    final percent = 100 * received ~/ total;
    if (percent == _last) return;
    _last = percent;
    for (final notify in progress) {
      notify(received / total);
    }
  }
}

final _uploadId = RegExp(r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$');

Uri? _secureUri(String value) {
  final uri = mediaUri(value);
  if (uri == null || uri.host.endsWith('.') || uri.host == 'api.telegram.org') return null;
  if (uri.host == 'ucarecdn.com' && (uri.pathSegments.isEmpty ||
      !_uploadId.hasMatch(uri.pathSegments.first))) return null;
  return uri;
}

extension _Transfer on StickerCacheService {
  Future<Uint8List?> _download(String reference, String? pack, String? id,
      int version, TelegramStickerService? telegram, _Fetch task) async {
    var origin = reference;

    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) {
        await _delay(Duration(milliseconds: 300 << (attempt - 1)));
      }
      try {
        final fileId = StickerCacheService._id.hasMatch(origin) ? origin : null;
        final service = fileId == null ? null : telegram ?? TelegramStickerService.instance;
        final url = service == null ? origin : await service.resolve(fileId!);
        if (url == null) {
          if (service != null && pack != null && id != null && attempt == 0) {
            final renewed = await service.renewFile(pack, id, preview: task.preview);
            if (renewed != null && renewed.isNotEmpty && renewed != fileId) {
              origin = renewed;
              continue;
            }
          }
          if (task.preview) return null;
          continue;
        }
        final uri = _secureUri(url);
        if (uri == null) return null;
        final response = await _request(uri, task, gateway: service != null);
        if (response.$2 != null) return response.$2;
        final status = response.$1;
        if (const {401, 403, 404, 410}.contains(status)) {
          if (service != null) {
            service.invalidateLink(fileId!, url);
          } else {
            if (pack == null || id == null) return null;
            final catalog = _catalog ?? StickerCatalogService.instance;
            await catalog.load(force: true).timeout(requestTimeout);
            final next = catalog.findById(pack, id, version)?.url;
            if (next == null || next == origin || _secureUri(next) == null) return null;
            origin = next;
          }
        } else if (status < 500 && status != 408 && status != 429) {
          return null;
        }
      } on TimeoutException {
        continue;
      } on IOException {
        continue;
      } on http.ClientException {
        continue;
      }
    }
    return null;
  }

  Future<(int, Uint8List?)> _request(Uri uri, _Fetch task, {required bool gateway}) async {
    final client = _client?.call() ?? (gateway
        ? http.Client()
        : IOClient(HttpClient()..connectionFactory = connectPublicMedia));
    final abort = Completer<void>();
    Future<(int, Uint8List?)> read() async {
      var current = uri;
      for (var hop = 0; hop < 4; hop++) {
        final request = http.AbortableRequest('GET', current, abortTrigger: abort.future)
          ..followRedirects = false;
        final response = await client.send(request);
        final status = response.statusCode;
        if (abort.isCompleted || status != 200 || (response.contentLength ?? 0) > _maxEncoded) {
          await response.stream.listen(null).cancel();
          if (!abort.isCompleted && !gateway && const {301, 302, 303, 307, 308}.contains(status)) {
            final location = response.headers['location'];
            if (location == null) return (status, null);
            final redirect = _secureUri(current.resolve(location).toString());
            if (redirect == null) return (status, null);
            current = redirect;
            continue;
          }
          return (status, null);
        }
        final output = BytesBuilder(copy: false);
        final length = response.headers.containsKey('content-encoding') ? null : response.contentLength;
        await for (final chunk in response.stream) {
          if (abort.isCompleted || output.length + chunk.length > _maxEncoded) return (413, null);
          output.add(chunk);
          if (length != null && output.length > length) return (400, null);
          task.update(output.length, length);
        }
        if (length != null && output.length != length) return (502, null);
        return (200, output.takeBytes());
      }
      return (302, null);
    }
    try {
      return await read().timeout(requestTimeout);
    } finally {
      abort.complete();
      client.close();
    }
  }
}
