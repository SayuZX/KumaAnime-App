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
        revision: _revision(message),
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
  static String _revision(ChatMessage row) => cacheDigest(jsonEncode([
    row.senderId,
    row.type.name,
    nchatFileNameOf(row),
    nchatFileSizeOf(row),
    row.extras['mime']?.toString(),
    row.extras['subtype']?.toString(),
    row.extras['mediaQuality']?.toString(),
  ]));

  bool _matches(ChatMessage row) =>
      identical(message, row) ||
      row.expiresAt == message.expiresAt &&
          row.extras['clientMessageId'] == message.extras['clientMessageId'] &&
          _revision(row) == record.revision;

  int get _expected => thumbnail ? 0 : nchatFileSizeOf(message);
  bool get thumbnail => _width > 0;
  File? _file;
  File? get file => _valid ? _file : null;
  double? _progress;
  double? get progress => _progress;
  bool get running => _pending != null && !_stopped;
  bool _paused = false;
  bool _policyPaused = false;
  Future<void>? _holding;
  bool get paused => _paused;
  bool _failed = false;
  bool get failed => _failed;
  bool _expired = false;
  bool get expired => _expired;
  String? get _mediaId => mediaIdOf(message.mediaUrl);
  bool get original => !thumbnail && _mediaId != null;
  bool _direct = false;
  bool get autoReceiveAllowed {
    final settings = NChatSettings.instance;
    if (!_valid ||
        settings.owner != uid ||
        uid != storageOwner ||
        (original && _manager._onHold(uid, _mediaId!)))
      return false;
    final max = settings.number('maxDownloadMB', room: room) * mib;
    if (max > 0 && nchatFileSizeOf(message) > max) return false;
    return autoDownloadAllowed(
      NChatUsage.instance.network,
      wifi: settings.flag('autoWifi', room: room),
      mobile: settings.flag('autoMobile', room: room),
      roaming: settings.flag('autoRoaming', room: room),
      saver: settings.flag('dataSaver'),
      lowBandwidth: settings.flag('lowBandwidth'),
      thumbnail: false,
    );
  }

  Future<File?> resumePending({required bool direct}) {
    if (_pending != null) return _pending!;
    if (!autoReceiveAllowed) return Future.value(file);
    _paused = _failed = false;
    _direct = direct;
    return start(automatic: true);
  }

  Future<void> requestResend() async {
    if (!_valid || uid != storageOwner)
      throw const NovaMemberException('unauthenticated', 'account_changed');
    await MediaCoordinator.instance.requestResend(uid, room, message);
  }

  bool _automatic = false;
  bool _playback = false;
  bool _stopped = false;
  bool _retired = false;
  Future<File?>? _lookup;
  Future<File?>? _previous;
  Future<File?>? _pending;
  HttpClient? _client;
  bool get _visible => hasListeners;
  void _held() {
    _paused = true;
    _file = null;
    _progress = null;
    notifyListeners();
  }

  bool get _evictable =>
      !hasListeners &&
      _pending == null &&
      _previous == null &&
      _lookup == null &&
      !_policyPaused &&
      (original || !_paused);
  bool get _valid =>
      !_retired &&
      uid.isNotEmpty &&
      uid == downloadOwner(room) &&
      _manager._guest == (_downloadUser?.isAnonymous ?? false) &&
      room.isNotEmpty &&
      message.id.isNotEmpty &&
      message.extras['viewOnce'] != true &&
      !message.deleted &&
      !message.isHiddenFor(uid);

  bool get _permitted => !_stopped && _allowedByPolicy;

  bool get _allowedByPolicy {
    if (!_valid || _manager._removing.contains(record.id))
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
    if (_automatic && original) return autoReceiveAllowed;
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
    if (_previous != null) {
      try {
        await _previous;
      } finally {
        _previous = null;
      }
    }
    if (!_valid || _manager._removing.contains(record.id)) return null;
    try {
      if (original) {
        if (uid != storageOwner) return null;
        final local = await MediaCoordinator.instance.local(uid, room, message);
        if (!_valid) return null;
        if (local == null) {
          if (_file != null) _removed();
          return null;
        }
        if (_file?.path != local.path) {
          _file = local;
          _progress = 1;
          _expired = _failed = _paused = _policyPaused = false;
          notifyListeners();
        }
        return local;
      }
      final cache = await _manager.cacheFor(uid);
      final local = await cache.verified(record, expected: _expected);
      if (local == null || !_valid || _manager._removing.contains(record.id)) {
        if (_file != null) _removed();
        return null;
      }
      if (_file == null) {
        _file = local;
        _progress = 1;
        _expired = _failed = _paused = false;
        notifyListeners();
      }
      return local;
    } on FileSystemException {
      return _unavailable();
    } on PlatformException {
      return _unavailable();
    } on HiveError {
      return _unavailable();
    } on NovaMemberException {
      return _unavailable();
    } on FormatException {
      return _unavailable();
    }
  }

  File? _unavailable() {
    if (_file != null) _removed();
    return null;
  }

  Future<File?> start({bool automatic = false, bool playback = false}) {
    if (message.extras['viewOnce'] == true) return Future.value();
    if (_pending == null || playback) _playback = playback;
    return _begin(automatic, null);
  }

  Future<File?> saveThumbnail(Uint8List bytes) {
    if (!thumbnail || bytes.isEmpty || bytes.length > 5 * mib)
      return Future.value();
    return _begin(false, bytes);
  }

  Future<File?> _begin(bool automatic, Uint8List? preview) {
    if (!_valid || _manager._removing.contains(record.id) ||
        automatic && _holding != null) {
      return Future.value();
    }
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
    if (automatic && (_paused || _failed)) return Future.value(file);
    // A view can retain an idle task beyond cache eviction. Do not displace a
    // newer transfer and lose the manager's lock on the same partial file.
    final current = _manager._tasks[record.id];
    if (current != null && !identical(current, this)) {
      if (!current._matches(message)) return Future.value();
      return preview == null
          ? current.start(automatic: automatic, playback: _playback)
          : current.saveThumbnail(preview);
    }
    _manager._tasks[record.id] = this;
    _automatic = automatic;
    _stopped = _failed = _paused = _policyPaused = _expired = false;
    final work = _run(preview).whenComplete(() {
      _client?.close(force: true);
      _client = null;
      _pending = null;
      _direct = false;
      notifyListeners();
      _manager._changed();
      if (_policyPaused) scheduleMicrotask(_resumeIfAllowed);
    });
    _pending = work;
    scheduleMicrotask(() {
      notifyListeners();
      _manager._changed();
    });
    return work;
  }

  Future<File?> _receiveOriginal() async {
    if (uid != storageOwner || _automatic && !autoReceiveAllowed) return null;
    final coordinator = MediaCoordinator.instance;
    final receive = _direct ? coordinator.acceptOffer : coordinator.receive;
    final local = await receive(
      uid,
      room,
      message,
      allowed: () => _permitted && uid == storageOwner,
      progress: (fraction) {
        if (!_stopped) {
          _progress = fraction;
          notifyListeners();
        }
      },
    );
    if (!_valid || _stopped) return null;
    if (_direct) return local;
    _file = local;
    _progress = 1;
    unawaited(_afterReceive(local));
    return local;
  }

  Future<void> _afterReceive(File local) async {
    final visual =
        message.type == MessageType.video ||
        message.type == MessageType.image ||
        message.type == MessageType.gif;
    if (!visual || !_valid || message.expiresAt != null) return;
    final thumb = _manager.task(room, message, thumbnail: true);
    if (!thumb.running) await thumb.start();
    if (!_valid ||
        !(Platform.isAndroid || Platform.isIOS) ||
        !MediaPreferences.saveToGallery(uid) ||
        message.senderId == uid)
      return;
    try {
      final allowed = await DeviceMediaService.instance.canSave();
      if (!allowed || !_valid || !MediaPreferences.saveToGallery(uid)) return;
      await DeviceMediaService.instance.save(
        local,
        video: message.type == MessageType.video,
      );
    } on PlatformException {
      return;
    } on FileSystemException {
      return;
    }
  }

  Future<File?> _run(Uint8List? preview) async {
    try {
      if (_holding != null) {
        await _holding;
        if (!_valid || _stopped) return null;
        _paused = false;
      }
      if (original && !_automatic && _manager._onHold(uid, _mediaId!)) {
        await (await appBox()).delete(NChatDownloads._held(uid, _mediaId!));
      }
      final cachedFile = await cached;
      if (!_valid || _stopped) return null;
      if (cachedFile != null) return cachedFile;
      if (_automatic && NChatUsage.instance.network == NChatNetwork.unknown) {
        await NChatUsage.instance.refreshNetwork();
      }
      if (!_permitted) return null;
      if (original) return await _receiveOriginal();
      final cache = await _manager.cacheFor(uid);
      final partial = cache.file(record, partial: true);
      final uri = thumbnail
          ? thumbnailUri(message, _width)
          : mediaUri(message.mediaUrl);
      if (thumbnail && preview == null &&
          (_mediaId != null || message.type == MessageType.video || uri == null)) {
        final full = await _manager.task(room, message).cached;
        if (full != null && _permitted) {
          preview = await MediaPreparation.thumbnail(full, message, _width);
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
        await cache.beginTransfer(record, null, preview.length);
        if (!_permitted) return null;
        await partial.writeAsBytes(preview, flush: true);
      } else {
        if (!await _download(cache, partial, uri!)) return null;
      }
      if (!_permitted) return null;
      final local = await cache.commitTransfer(record, allowed: () => _permitted);
      if (local == null || !_valid || _stopped) return null;
      _file = local;
      _progress = 1;
      _manager._scheduleCleanup();
      return local;
    } on NovaMemberException catch (error) {
      _expired = error.message == 'media_expired';
      _failed = !_stopped && !_expired && error.code != 'cancelled';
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
    final validator = old != null && old.matches(record) && old.checksum == null
        ? old.validator
        : null;
    var offset = MediaDownloadResponse.resumable(validator) && await partial.exists()
        ? await partial.length()
        : 0;
    if (!_permitted) return false;
    if (offset > _limit && _automatic) return false;
    final previousTotal = old?.total;
    if (offset > _limit ||
        _expected > 0 && offset >= _expected ||
        previousTotal != null && offset >= previousTotal) {
      offset = 0;
    }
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
      var useRange = offset > 0 || record.category == CacheCategory.videos;
      for (var hops = 0; hops <= 4; hops++) {
        final request = await client.getUrl(uri).timeout(_timeout);
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (useRange) {
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
        }
        if (offset > 0) request.headers.set('If-Range', validator!);
        if (!_permitted) return false;
        final response = await request.close().timeout(_timeout);
        if (response.isRedirect) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          final redirected = location == null
              ? null
              : mediaUri(uri.resolve(location).toString());
          if (redirected == null) throw const HttpException('Invalid redirect');
          await response.listen(null).cancel();
          uri = redirected;
          continue;
        }
        if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
            useRange) {
          await response.listen(null).cancel();
          useRange = false;
          offset = 0;
          continue;
        }
        final headers = response.headers;
        final MediaDownloadResponse plan;
        try {
          plan = MediaDownloadResponse.validate(
            status: response.statusCode,
            offset: offset,
            contentLength: response.contentLength,
            expected: _expected,
            range: headers.value(HttpHeaders.contentRangeHeader),
            encoding: headers.value(HttpHeaders.contentEncodingHeader),
            etag: headers.value(HttpHeaders.etagHeader),
            validator: validator,
            previousTotal: previousTotal,
          );
        } on HttpException {
          if (!useRange || response.statusCode != HttpStatus.partialContent) {
            rethrow;
          }
          // A stale or inconsistent range must never be appended. Retry this
          // representation once without a Range header, retaining the prefix
          // until the replacement response has itself passed validation.
          await response.listen(null).cancel();
          useRange = false;
          offset = 0;
          continue;
        }
        offset = plan.offset;
        final total = plan.total;
        if (total > _limit) {
          if (!_automatic) throw const HttpException('File too large');
          return false;
        }
        if (total > mib) {
          final free = await NChatUsage.instance.availableSpace();
          if (free != null && free < total - offset + 8 * mib) {
            throw const NovaMemberException('resource-exhausted', 'storage');
          }
        }
        if (!_permitted || await FileSystemEntity.isLink(partial.path)) {
          return false;
        }
        if (offset == 0 && await partial.exists()) await partial.delete();
        await cache.beginTransfer(record, plan.validator, total);
        if (!_permitted) return false;
        _progress = total > 0 ? offset / total : null;
        final handle = await partial.open(
          mode: offset > 0 ? FileMode.append : FileMode.write,
        );
        var received = offset;
        final throttle = Stopwatch()..start();
        try {
          if (await handle.length() != offset ||
              await FileSystemEntity.isLink(partial.path)) {
            throw const HttpException('Partial media changed');
          }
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
            plan.checkLength(received, complete: false);
            await handle.writeFrom(chunk);
            if (total > 0 && throttle.elapsedMilliseconds >= 120) {
              _progress = (received / total).clamp(0.0, 1.0);
              notifyListeners();
              throttle.reset();
            }
          }
          plan.checkLength(received, complete: true);
          await handle.flush();
        } finally {
          await handle.close();
        }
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
    if (original) _holding ??= _hold();
    _suspend();
  }

  Future<void> _hold() async {
    try {
      await _manager.holdOriginal(uid, _mediaId!);
    } on HiveError {
      _failed = true;
    } on FileSystemException {
      _failed = true;
    } finally {
      _holding = null;
    }
  }

  void _resumeIfAllowed() {
    if (!_policyPaused || !_allowedByPolicy) return;
    _paused = _policyPaused = false;
    unawaited(start(automatic: _automatic, playback: _playback));
  }

  void _suspend({bool policy = false}) {
    _policyPaused = policy && !_direct;
    _paused = true;
    _interrupt();
    notifyListeners();
    _manager._changed();
  }

  void cancel() {
    if (!_valid) return;
    if (original && file == null) {
      _holding ??= _hold();
    }
    _paused = _policyPaused = _failed = false;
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
      if (original) {
        await MediaCoordinator.instance.cancelDownload(uid, _mediaId!);
        return;
      }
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
    if (original || !_valid || _manager.active(record.id)) return;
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
    _failed = _paused = _policyPaused = _expired = false;
    notifyListeners();
  }

  void _logout() {
    _retired = true;
    _interrupt();
    _removed();
  }
}
