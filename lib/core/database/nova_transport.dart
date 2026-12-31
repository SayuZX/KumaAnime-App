part of 'nova_store.dart';

Object? _encodeValue(Object? value) {
  if (value is DateTime) value = Timestamp.fromDate(value);
  if (value is Timestamp)
    return {
      r'$time': [value.seconds, value.nanoseconds],
    };
  if (value is NovaField) return value.toJson();
  throw _failure('invalid-argument', 'invalid_value');
}

String _encode(Object value) => jsonEncode(value, toEncodable: _encodeValue);

_Data _decode(String text) {
  final decoded = jsonDecode(
    text,
    reviver: (_, value) {
      if (value is _Data && value.length == 1 && value.containsKey(r'$time')) {
        if (value[r'$time'] case [int seconds, int nanos]) {
          if (nanos >= 0 &&
              nanos < 1000000000 &&
              seconds >= -62135596800 &&
              seconds < 253402300800) {
            return Timestamp(seconds, nanos);
          }
        }
        throw const FormatException('invalid_time');
      }
      return value;
    },
  );
  if (decoded is! _Data) throw const FormatException('invalid_response');
  return decoded;
}

final _reasonPattern = RegExp(r'^[a-z][a-z0-9_-]{0,79}$');

FirebaseException _remoteError(Object? error, int status) {
  if (error case {'code': String code} when _reasonPattern.hasMatch(code)) {
    final message = (error as Map)['message'];
    return _failure(
      code,
      message is String && _reasonPattern.hasMatch(message) ? message : null,
    );
  }
  if (status == 404) return _failure('not-found', 'unknown_endpoint');
  return _failure(switch (status) {
    400 || 422 => 'invalid-argument',
    401 => 'unauthenticated',
    403 => 'permission-denied',
    408 || 504 => 'deadline-exceeded',
    409 || 412 => 'aborted',
    429 => 'resource-exhausted',
    >= 500 => 'unavailable',
    _ => 'data-loss',
  });
}

final class _Result {
  const _Result(this.result, {this.cached = false});

  final _Data result;
  final bool cached;
  Iterable<_Data> get docs => (result['docs'] as List).cast<_Data>();

  factory _Result.parse(_Data message, int status) {
    if (status != 200 || message.containsKey('error')) {
      throw _remoteError(message['error'], status);
    }
    final result = message['result'];
    if (result is! _Data) throw _failure('data-loss');
    return _Result(result);
  }

  void validateRows(String path) {
    final rows = result['docs'];
    if (rows is! List) throw _failure('data-loss');
    final document = path.split('/').length.isEven;
    if (document && rows.length > 1) throw _failure('data-loss');
    for (final row in rows) {
      if (row case {'path': String key, 'version': String _, 'data': _Data _}) {
        if (document
            ? key == path
            : key.startsWith('$path/') && key.lastIndexOf('/') == path.length) {
          continue;
        }
      }
      throw _failure('data-loss');
    }
  }
}

Future<WebSocket> _openSocket(Uri endpoint, Map<String, String> headers) =>
    WebSocket.connect(
      endpoint.toString(),
      headers: headers,
      compression: CompressionOptions.compressionOff,
    );

final class _Session {
  _Session(this.store, this.account) {
    NChatUsage.instance.syncPaused.addListener(_syncChanged);
  }

  final NovaStore store;
  final _Account? account;
  http.Client? _http;
  late final _ReadCache _cache = _ReadCache(account!);
  final _bySpec = <String, _Watch>{};
  final _byId = <int, _Watch>{};
  WebSocket? _socket;
  Timer? _reconnect;
  Completer<void>? _opening;
  bool _disposed = false;
  int _nextId = 0;
  int _failures = 0;

  bool get active =>
      !_disposed &&
      account != null &&
      account == _identity(store._auth.currentUser);

  void check() {
    if (!active) throw _failure('unauthenticated', 'account_changed');
  }

  Future<String> _token({bool refresh = false, Future<void>? cancelled}) async {
    check();
    final lookup = SessionTokens.read(store._auth.currentUser!, refresh: refresh);
    final token =
        await (cancelled == null
                ? lookup
                : Future.any<String?>([
                    lookup,
                    cancelled.then<String?>((_) => null),
                  ]))
            .timeout(const Duration(seconds: 15));
    check();
    if (token == null || token.isEmpty) throw _failure('unauthenticated');
    return token;
  }

  Future<_Result> post(_Data payload) =>
      _postEncoded(_encode(payload), chat: isNChatPayload(payload));

  void _meter({int up = 0, int down = 0}) {
    if (account case final owner? when !owner.guest) {
      NChatUsage.instance.transfer(
        owner.uid,
        up: up,
        down: down,
        kind: TrafficKind.messages,
      );
    }
  }

  Future<_Result> _postEncoded(String payload, {required bool chat}) async {
    check();
    try {
      final token = await _token();
      final proof = await NovaSessionKey.headers(store._auth.currentUser);
      check();
      final request = http.Request('POST', novaMemberEndpoint('data'))
        ..followRedirects = false
        ..headers.addAll({
          HttpHeaders.authorizationHeader: 'Bearer $token',
          ...proof,
          HttpHeaders.contentTypeHeader: 'application/json',
          HttpHeaders.acceptHeader: 'application/json',
        })
        ..bodyBytes = utf8.encode(payload);
      final response = await (_http ??= store._client())
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
      if (chat)
        _meter(up: request.bodyBytes.length, down: response.bodyBytes.length);
      check();
      try {
        return _Result.parse(
          _decode(utf8.decode(response.bodyBytes)),
          response.statusCode,
        );
      } on FormatException {
        throw _remoteError(null, response.statusCode);
      }
    } on TimeoutException {
      throw _failure('deadline-exceeded');
    } on http.ClientException {
      throw _failure('unavailable', 'network_unavailable');
    } on IOException {
      throw _failure('unavailable', 'network_unavailable');
    } on FirebaseException catch (error) {
      if (active && const {'session_revoked', 'invalid_session'}.contains(error.message))
        store._denials.add(account!.uid);
      if (error.code == 'network-request-failed')
        throw _failure('unavailable', 'network_unavailable');
      rethrow;
    }
  }

  Future<_Result> read(_Data spec, {required bool serverOnly}) async {
    check();
    final path = spec['path'] as String;
    final encoded = _encode(spec);
    final key = serverOnly ? null : _cache.key(path, encoded);
    try {
      final result = await _postEncoded(encoded, chat: isNChatPath(path));
      check();
      result.validateRows(path);
      if (key != null) unawaited(_cache.put(key, result));
      return result;
    } on FirebaseException catch (error) {
      check();
      if (key != null) {
        if (error.code == 'permission-denied') unawaited(_cache.remove(key));
        if (error.code == 'unavailable' || error.code == 'deadline-exceeded') {
          final cached = await _cache.get(key, path);
          check();
          if (cached != null) return cached;
        }
      }
      rethrow;
    }
  }

  void invalidate(List<_Data> writes) {
    if (writes.isNotEmpty) unawaited(_cache.invalidate(writes));
  }

  Stream<_Result> watch(_Data spec, {required bool serverOnly}) {
    final encoded = _encode(spec);
    final path = spec['path'] as String;
    return Stream<_Result>.multi((listener) {
      if (!active) {
        listener.addError(_failure('unauthenticated'));
        listener.close();
        return;
      }
      final existing = _bySpec[encoded];
      final watch =
          existing ??
          _Watch(++_nextId, encoded, path, _cache.key(path, encoded));
      watch.listeners.add(listener);
      final initial = watch.latest;
      if (initial == null || (initial.cached && serverOnly)) {
        watch.expectFirst(listener, serverOnly: serverOnly);
      }
      listener.onCancel = () {
        watch.clearDeadline(listener);
        watch.listeners.remove(listener);
        if (watch.listeners.isNotEmpty || _byId[watch.id] != watch) return;
        if (_socket case final socket?) _send(socket, watch, cancel: true);
        _remove(watch);
      };
      if (existing != null) {
        if (existing.latest case final result?) listener.add(result);
        return;
      }
      _bySpec[encoded] = watch;
      _byId[watch.id] = watch;
      final key = watch.cacheKey;
      if (key != null && !serverOnly) {
        unawaited(
          _cache.get(key, path).then((cached) {
            if (cached != null &&
                active &&
                _byId[watch.id] == watch &&
                watch.latest == null) {
              watch.publish(cached);
            }
          }),
        );
      }
      if (!watch.paused) {
        final socket = _socket;
        if (socket == null) {
          unawaited(_connect());
        } else {
          _send(socket, watch);
        }
      }
    }).where((event) => active && (!serverOnly || !event.cached));
  }

  void _send(WebSocket socket, _Watch watch, {bool cancel = false}) {
    if (cancel != watch.subscribed) return;
    final frame = cancel
        ? jsonEncode({'id': watch.id, 'cancel': true})
        : watch.frame;
    socket.add(frame);
    watch.subscribed = !cancel;
    if (watch.chat) _meter(up: frameBytes(frame));
  }

  void _syncChanged() {
    if (_byId.isEmpty || !active) return;
    if (!_byId.values.any((watch) => !watch.paused)) {
      _disconnect();
      return;
    }
    final socket = _socket;
    if (socket == null) {
      unawaited(_connect());
      return;
    }
    for (final watch in _byId.values) {
      _send(socket, watch, cancel: watch.paused);
    }
  }

  void _remove(_Watch watch) {
    _byId.remove(watch.id);
    _bySpec.remove(watch.spec);
    if (_byId.isEmpty) _disconnect();
  }

  Future<void> _connect({bool refresh = false}) async {
    if (_opening != null ||
        _socket != null ||
        _reconnect != null ||
        !active ||
        !_byId.values.any((watch) => !watch.paused))
      return;
    final attempt = _opening = Completer<void>();
    try {
      final token = await _token(refresh: refresh, cancelled: attempt.future);
      if (attempt.isCompleted || _byId.isEmpty || !active) return;
      final proof = await NovaSessionKey.headers(store._auth.currentUser);
      if (attempt.isCompleted || _byId.isEmpty || !active) return;
      final opening = store._connect(
        novaMemberEndpoint('live').replace(scheme: 'wss'),
        {HttpHeaders.authorizationHeader: 'Bearer $token', ...proof},
      );
      // Socket upgrades cannot be cancelled. Stop waiting when the last
      // listener leaves and close a late socket rather than sharing it.
      final socket = await Future.any<WebSocket?>([
        opening,
        attempt.future.then<WebSocket?>((_) => null),
      ]).timeout(const Duration(seconds: 20), onTimeout: () => null);
      if (socket == null) {
        unawaited(
          opening.then<void>(
            (lateSocket) => lateSocket.close(),
            onError: (Object _) {},
          ),
        );
        if (!attempt.isCompleted) _retry();
        return;
      }
      if (attempt.isCompleted ||
          !active ||
          !_byId.values.any((watch) => !watch.paused)) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      socket.pingInterval = const Duration(seconds: 25);
      socket.listen(
        (frame) => _receive(socket, frame),
        onError: (Object _) => _lost(socket),
        onDone: () => _lost(socket),
        cancelOnError: true,
      );
      for (final watch in _byId.values) {
        if (!watch.paused) _send(socket, watch);
      }
    } on WebSocketException catch (error) {
      if (attempt.isCompleted || !active) return;
      if (error.httpStatusCode == 401 && !account!.guest) {
        store._denials.add(account!.uid);
      }
      _retry(refresh: error.httpStatusCode == 401);
    } on IOException {
      if (!attempt.isCompleted) _retry();
    } on TimeoutException {
      if (!attempt.isCompleted) _retry();
    } on FirebaseException {
      if (!attempt.isCompleted) _retry(refresh: true);
    } finally {
      if (identical(_opening, attempt)) _opening = null;
    }
  }

  void _receive(WebSocket socket, Object? frame) {
    if (_socket != socket || !active) return;
    if (frame is! String) return _lost(socket);
    final _Data message;
    try {
      message = _decode(frame);
    } on FormatException {
      return _lost(socket);
    }
    final watch = _byId[message['id']];
    if (watch == null) return;
    if (watch.chat) _meter(down: frameBytes(frame));
    if (!watch.subscribed) return;
    final key = watch.cacheKey;
    try {
      final result = message.containsKey('delta')
          ? watch.expand(message['delta'])
          : _Result.parse(message, 200);
      result.validateRows(watch.path);
      _failures = 0;
      if (key != null) unawaited(_cache.put(key, result));
      watch.publish(result);
    } on FirebaseException catch (error) {
      if (error.code == 'unauthenticated' || error.code == 'unavailable') {
        return _lost(socket, refresh: error.code == 'unauthenticated');
      }
      if (key != null && error.code == 'permission-denied')
        unawaited(_cache.remove(key));
      _remove(watch);
      watch.finish(error);
    }
  }

  void _lost(WebSocket socket, {bool refresh = false}) {
    if (socket != _socket) return;
    for (final watch in _byId.values) {
      watch.subscribed = false;
    }
    _socket = null;
    unawaited(socket.close());
    if (!active) return;
    if (socket.closeCode == 4001) {
      unawaited(_connect(refresh: true));
      return;
    }
    for (final watch in _byId.values) {
      final previous = watch.latest;
      if (previous != null && !previous.cached) {
        if (watch.path == 'calls' || watch.path.startsWith('calls/')) {
          watch.latest = null;
        } else {
          watch.publish(_Result(previous.result, cached: true));
        }
      }
    }
    _retry(refresh: refresh);
  }

  void _retry({bool refresh = false}) {
    if (!active || _byId.isEmpty || _reconnect != null) return;
    final delay = (500 << min(_failures++, 6)) + Random().nextInt(500);
    _reconnect = Timer(Duration(milliseconds: delay), () {
      _reconnect = null;
      unawaited(_connect(refresh: refresh));
    });
  }

  void _disconnect() {
    _opening?.complete();
    _opening = null;
    for (final watch in _byId.values) {
      watch.subscribed = false;
    }
    _reconnect?.cancel();
    _reconnect = null;
    _failures = 0;
    final socket = _socket;
    _socket = null;
    unawaited(socket?.close());
  }

  void dispose() {
    NChatUsage.instance.syncPaused.removeListener(_syncChanged);
    _disposed = true;
    _disconnect();
    _http?.close();
    for (final watch in _byId.values) {
      watch.finish();
    }
    _byId.clear();
    _bySpec.clear();
  }
}

final class _Watch {
  _Watch(this.id, this.spec, this.path, this.cacheKey);

  final int id;
  final String spec;
  final String path;
  final String? cacheKey;
  late final bool chat = isNChatPath(path);
  bool subscribed = false;
  bool get paused =>
      chat &&
      NChatUsage.instance.syncPaused.value &&
      path != 'calls' &&
      !path.startsWith('calls/');
  final listeners = <MultiStreamController<_Result>>{};
  final _deadlines =
      <MultiStreamController<_Result>, ({Timer timer, bool serverOnly})>{};

  void expectFirst(
    MultiStreamController<_Result> listener, {
    required bool serverOnly,
  }) {
    final timer = Timer(const Duration(seconds: 25), () {
      _deadlines.remove(listener);
      if (!listener.isClosed) listener.addError(_failure('deadline-exceeded'));
    });
    _deadlines[listener] = (timer: timer, serverOnly: serverOnly);
  }

  void clearDeadline(MultiStreamController<_Result> listener) {
    _deadlines.remove(listener)?.timer.cancel();
  }

  _Result? latest;
  late final bool _incremental = path.startsWith('chats/') && path.endsWith('/messages');
  String get frame => _incremental
      ? '{"id":$id,"watch":$spec,"delta":true}'
      : '{"id":$id,"watch":$spec}';

  _Result expand(Object? delta) {
    final current = latest;
    if (!_incremental || current == null || current.cached || delta is! List) {
      throw _failure('unavailable');
    }
    final base = current.result['docs'] as List;
    final docs = List<_Data>.generate(delta.length, (index) {
      final row = delta[index];
      if (row is _Data) return row;
      if (row is int && row >= 0 && row < base.length) return base[row] as _Data;
      throw _failure('unavailable');
    }, growable: false);
    return _Result({'docs': docs});
  }

  void publish(_Result result) {
    latest = result;
    for (final listener in listeners) {
      if (!result.cached || _deadlines[listener]?.serverOnly != true)
        clearDeadline(listener);
      listener.add(result);
    }
  }

  void finish([FirebaseException? error]) {
    for (final listener in listeners) {
      clearDeadline(listener);
      if (error != null) listener.addError(error);
      listener.close();
    }
  }
}
