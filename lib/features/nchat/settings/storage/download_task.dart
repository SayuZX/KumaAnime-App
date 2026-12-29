part of 'downloads.dart';

class NChatDownload extends ChangeNotifier {
  NChatDownload._(
    this._manager,
    this.uid,
    this.room,
    this.message,
    String id,
    this._width,
  ) : record = CacheRecord(
        room: room,
        id: id,
        name: nchatFileNameOf(message),
        extension: _width == 0 ? mediaExtension(message) : 'jpg',
        category: _width == 0
            ? mediaCategory(message)
            : CacheCategory.thumbnails,
      );

  final NChatDownloads _manager;
  final String uid;
  final String room;
  final ChatMessage message;
  final CacheRecord record;
  final int _width;
  bool get thumbnail => _width > 0;
  File? _file;
  File? get file => _valid ? _file : null;
  double? _progress;
  double? get progress => _progress;
  bool get running => _pending != null && !_stopped;
  bool _paused = false;
  bool get paused => _paused;
  bool _failed = false;
  bool get failed => _failed;
  bool _automatic = false;
  bool _playback = false;
  bool _stopped = false;
  bool _retired = false;
  Future<File?>? _lookup;
  Future<File?>? _pending;
  HttpClient? _client;
  bool get _evictable =>
      !hasListeners && _pending == null && !_paused && !_failed;
  bool get _valid =>
      !_retired &&
      uid.isNotEmpty &&
      uid == downloadOwner(room) &&
      _manager._guest == (_downloadUser?.isAnonymous ?? false) &&
      room.isNotEmpty &&
      message.id.isNotEmpty &&
      !message.deleted &&
      !message.isHiddenFor(uid);

  bool get _permitted {
    if (!_valid || _stopped || _manager._removing.contains(record.id))
      return false;
    final settings = NChatSettings.instance;
    if (_automatic &&
        settings.owner != uid &&
        !(_manager._guest && settings.owner == null))
      return false;
    final usage = NChatUsage.instance;
    final saver = settings.flag('dataSaver');
    final low = settings.flag('lowBandwidth');
    if (usage.background &&
        (settings.flag('disableBackgroundDownloads') || saver || low))
      return false;
    return !_automatic ||
        autoDownloadAllowed(
          usage.network,
          wifi: settings.flag('autoWifi', room: room),
          mobile: settings.flag('autoMobile', room: room),
          roaming: settings.flag('autoRoaming', room: room),
          saver: saver,
          lowBandwidth: low,
          thumbnail: thumbnail,
        );
  }

  int get _limit {
    final cap = thumbnail ? 5 * mib : 100 * mib;
    if (!_automatic) return cap;
    final configured =
        NChatSettings.instance.number('maxDownloadMB', room: room) * mib;
    return configured > 0 && configured < cap ? configured : cap;
  }

  Future<File?> get cached =>
      _lookup ??= _find().whenComplete(() => _lookup = null);

  Future<File?> _find() async {
    if (!_valid) return null;
    try {
      final cache = await _manager.cacheFor(uid);
      final existing = cache.get(record.id);
      if (existing == null ||
          existing.room != room ||
          existing.extension != record.extension) {
        if (_file != null) _removed();
        return null;
      }
      final local = cache.file(record);
      if (await FileSystemEntity.isLink(local.path) ||
          !await local.exists() ||
          !_valid ||
          _manager._removing.contains(record.id)) {
        if (_file != null) _removed();
        return null;
      }
      if (_file == null) {
        _file = local;
        _progress = 1;
        notifyListeners();
      }
      return local;
    } on FileSystemException {
      return null;
    } on PlatformException {
      return null;
    } on HiveError {
      return null;
    }
  }

  Future<File?> start({bool automatic = false, bool playback = false}) {
    if (_pending == null || playback) _playback = playback;
    return _begin(automatic, null);
  }

  Future<File?> saveThumbnail(Uint8List bytes) {
    if (!thumbnail || bytes.isEmpty || bytes.length > 5 * mib)
      return Future.value();
    return _begin(false, bytes);
  }

  Future<File?> _begin(bool automatic, Uint8List? preview) {
    final pending = _pending;
    if (pending != null) {
      if (_stopped || (!automatic && _automatic)) {
        return pending.then<File?>((f) {
          if (f != null) return f;
          return _begin(automatic, preview);
        });
      }
      return pending;
    }
    if (!_valid || _manager._removing.contains(record.id)) {
      return Future.value();
    }
    if (automatic && (_paused || _failed)) return Future.value(file);
    // A view can retain an idle task beyond cache eviction. Do not displace a
    // newer transfer and lose the manager's lock on the same partial file.
    final current = _manager._tasks[record.id];
    if (current != null && !identical(current, this)) {
      return preview == null
          ? current.start(automatic: automatic, playback: _playback)
          : current.saveThumbnail(preview);
    }
    _manager._tasks[record.id] = this;
    _automatic = automatic;
    _stopped = _failed = _paused = false;
    final work = _run(preview).whenComplete(() {
      _client?.close(force: true);
      _client = null;
      _pending = null;
      notifyListeners();
      _manager._changed();
    });
    _pending = work;
    scheduleMicrotask(() {
      notifyListeners();
      _manager._changed();
    });
    return work;
  }

  Future<File?> _run(Uint8List? preview) async {
    try {
      final cachedFile = await cached;
      if (cachedFile != null) return cachedFile;
      if (_automatic && NChatUsage.instance.network == NChatNetwork.unknown) {
        await NChatUsage.instance.refreshNetwork();
      }
      if (!_permitted) return null;
      final cache = await _manager.cacheFor(uid);
      final partial = cache.file(record, partial: true);
      final uri = thumbnail
          ? thumbnailUri(message, _width)
          : mediaUri(message.mediaUrl);
      if (preview == null &&
          thumbnail &&
          message.type == MessageType.image &&
          uri == null) {
        final full = await _manager.task(room, message).cached;
        if (full != null) {
          preview = await FlutterImageCompress.compressWithFile(
            full.path,
            minWidth: _width,
            minHeight: _width,
            quality: 78,
          );
        }
      }
      if (!_permitted) return null;
      if (preview == null && uri == null) {
        _failed = !thumbnail;
        return null;
      }
      if (!thumbnail && _automatic && nchatFileSizeOf(message) > _limit)
        return null;
      await cache.prepare();
      if (await FileSystemEntity.isLink(partial.path) || !_permitted)
        return null;
      if (preview != null) {
        if (preview.isEmpty || preview.length > _limit) return null;
        await cache.register(record, null);
        if (!_permitted) return null;
        await partial.writeAsBytes(preview, flush: true);
      } else {
        if (!await _download(cache, partial, uri!)) return null;
      }
      if (!_permitted) return null;
      final local = await partial.rename(cache.file(record).path);
      if (!_valid) return null;
      _file = local;
      _progress = 1;
      _manager._scheduleCleanup();
      return local;
    } on IOException {
      _failed = !_stopped;
    } on TimeoutException {
      _failed = !_stopped;
    } on HiveError {
      _failed = !_stopped;
    } on PlatformException {
      _failed = !_stopped;
    } on FormatException {
      _failed = !_stopped;
    } on StateError {
      if (!_stopped) rethrow;
    } finally {
      if (_stopped && !_paused) await _discardPartial();
    }
    return null;
  }

  static const _timeout = Duration(seconds: 25);

  Future<bool> _download(ChatCache cache, File partial, Uri uri) async {
    final old = cache.get(record.id);
    final validator = old?.validator;
    var offset = validator != null && await partial.exists()
        ? await partial.length()
        : 0;
    if (!_permitted || offset > _limit) return false;
    if (_manager._inFlight >= NChatDownloads._parallel) {
      final slot = _slot = Completer<bool>();
      _manager._queue.add(slot);
      final granted = await slot.future;
      _slot = null;
      if (!granted) return false;
    } else {
      _manager._inFlight++;
    }
    try {
      if (!_permitted) return false;
      final client = HttpClient()
        ..connectionTimeout = _timeout
        ..autoUncompress = false
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = connectPublicMedia;
      _client = client;
      for (var hops = 0; hops <= 4; hops++) {
        final request = await client.getUrl(uri).timeout(_timeout);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (offset > 0) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
          request.headers.set('If-Range', validator!);
        }
        if (!_permitted) return false;
        final response = await request.close().timeout(_timeout);
        if (response.isRedirect) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          final redirected = location == null
              ? null
              : mediaUri(uri.resolve(location).toString());
          if (redirected == null) throw const HttpException('Invalid redirect');
          uri = redirected;
          continue;
        }
        final etag = response.headers.value(HttpHeaders.etagHeader);
        var total = response.contentLength;
        if (response.statusCode == HttpStatus.partialContent) {
          final range =
              response.headers.value(HttpHeaders.contentRangeHeader) ?? '';
          final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(range);
          if (offset == 0 ||
              match == null ||
              int.tryParse(match[1]!) != offset ||
              (etag != null && etag != validator))
            throw const HttpException('Invalid range');
          total = int.parse(match[3]!);
          if (int.parse(match[2]!) != total - 1)
            throw const HttpException('Incomplete range');
        } else if (response.statusCode == HttpStatus.ok) {
          offset = 0;
        } else {
          if (response.statusCode == 416 &&
              offset > 0 &&
              _permitted &&
              await partial.exists()) {
            await partial.delete();
            offset = 0;
            continue;
          }
          throw HttpException('HTTP ${response.statusCode}');
        }
        if (total > _limit) {
          if (!_automatic) throw const HttpException('File too large');
          return false;
        }
        if (!_permitted) return false;
        if (offset == 0 && await partial.exists()) await partial.delete();
        await cache.register(
          record,
          etag != null && etag.startsWith('"') ? etag : null,
        );
        final handle = await partial.open(
          mode: offset > 0 ? FileMode.append : FileMode.write,
        );
        var received = offset;
        final throttle = Stopwatch()..start();
        try {
          await for (final chunk in response.timeout(_timeout)) {
            if (!_manager._guest && _valid) {
              NChatUsage.instance.transfer(
                uid,
                down: chunk.length,
                kind: _playback ? TrafficKind.streaming : TrafficKind.media,
              );
            }
            if (!_permitted) return false;
            received += chunk.length;
            if (received > _limit) throw const HttpException('File too large');
            await handle.writeFrom(chunk);
            if (total > 0 && throttle.elapsedMilliseconds >= 120) {
              _progress = (received / total).clamp(0.0, 1.0);
              notifyListeners();
              throttle.reset();
            }
          }
        } finally {
          await handle.close();
        }
        if (received == 0 || (total >= 0 && total != received))
          throw const HttpException('Incomplete file');
        return true;
      }
      throw const HttpException('Too many redirects');
    } finally {
      if (_manager._queue.isEmpty) {
        _manager._inFlight--;
      } else {
        _manager._queue.removeFirst().complete(true);
      }
    }
  }

  Completer<bool>? _slot;

  void _interrupt() {
    _stopped = true;
    final slot = _slot;
    if (slot != null && _manager._queue.remove(slot)) slot.complete(false);
    _client?.close(force: true);
  }

  void pause() {
    if (!running) return;
    _paused = true;
    _interrupt();
    notifyListeners();
    _manager._changed();
  }

  void cancel() {
    _paused = _failed = false;
    _progress = file == null ? null : 1;
    _interrupt();
    if (_pending == null) {
      // A resume must wait until cancellation has finished unlinking .part.
      _pending = _discardPartial().then<File?>((_) => null).whenComplete(() {
        _pending = null;
        _manager._changed();
      });
    }
    notifyListeners();
    _manager._changed();
  }

  Future<void> _discardPartial() async {
    bool ownsPartial() =>
        _valid &&
        identical(_manager._tasks[record.id], this) &&
        !_manager._removing.contains(record.id);
    if (!ownsPartial()) return;
    try {
      final cache = await _manager.cacheFor(uid);
      final partial = cache.file(record, partial: true);
      if (await partial.exists() && ownsPartial() && !running) {
        await partial.delete();
      }
    } on FileSystemException {
      // OS eviction won the race.
    } on HiveError {
      // Cleanup reconciles the partial when the index reopens.
    } on PlatformException {
      // App cache is currently unavailable.
    }
  }

  Future<void> clear() async {
    if (!_valid || _manager.active(record.id)) return;
    final cache = await _manager.cacheFor(uid);
    final items = await cache.scan(room: room);
    await _manager.remove(
      uid,
      items.where((item) => item.record.id == record.id),
      room: room,
    );
    if (!await cache.file(record).exists() &&
        _valid &&
        !_manager.active(record.id)) {
      _removed();
    }
  }

  void _removed() {
    _file = null;
    _progress = null;
    _failed = _paused = false;
    notifyListeners();
  }

  void _logout() {
    _retired = true;
    _interrupt();
    _removed();
  }
}
