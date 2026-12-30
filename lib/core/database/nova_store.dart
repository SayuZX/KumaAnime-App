import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:crypto/crypto.dart' show sha256;
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaMemberEndpoint;
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

export 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
export 'package:firebase_core/firebase_core.dart' show FirebaseException;

part 'nova_cache.dart';
part 'nova_transport.dart';

typedef _Data = Map<String, dynamic>;
typedef _Account = ({String uid, bool guest});

_Account? _identity(User? user) =>
    user == null ? null : (uid: user.uid, guest: user.isAnonymous);

FirebaseException _failure(String code, [String? reason]) =>
    FirebaseException(plugin: 'nova_store', code: code, message: reason);

/// References, batches and subscriptions belong to the session that created
/// them. Linking a guest changes authorization even when the uid stays equal.
final class NovaStore {
  NovaStore({
    FirebaseAuth? auth,
    http.Client Function() client = http.Client.new,
    Future<WebSocket> Function(Uri, Map<String, String>) connect = _openSocket,
  }) : _source = auth,
       _client = client,
       _connect = connect;

  static final instance = NovaStore();
  final _denials = StreamController<String>.broadcast();
  Stream<String> get accessDenied => _denials.stream;
  final FirebaseAuth? _source;
  FirebaseAuth get _auth => _source ?? FirebaseAuth.instance;
  final http.Client Function() _client;
  final Future<WebSocket> Function(Uri, Map<String, String>) _connect;
  _Session? _active;
  StreamSubscription<User?>? _changes;

  String? get currentUid => _auth.currentUser?.uid;

  void _syncSession() {
    if (_active?.account == _identity(_auth.currentUser)) return;
    _active?.dispose();
    _active = null;
  }

  _Session get _session {
    _changes ??= _auth.userChanges().listen((_) => _syncSession());
    _syncSession();
    return _active ??= _Session(this, _identity(_auth.currentUser));
  }

  Future<void> close() async {
    _active?.dispose();
    _active = null;
    final observer = _changes;
    _changes = null;
    await observer?.cancel();
    await _ReadCache._pending;
  }

  NovaCollection collection(String path) {
    _validatePath(path, document: false);
    return NovaCollection._(_session, path);
  }

  NovaDocument doc(String path) {
    _validatePath(path, document: true);
    return NovaDocument._(_session, path);
  }

  NovaBatch batch() => NovaBatch._(_session);

  Future<String?> lookupEmail(String handle) async {
    final response = await _session.post({'handle': handle});
    final email = response.result['email'];
    if (email != null && email is! String) throw _failure('data-loss');
    return email as String?;
  }

  Future<T> runTransaction<T>(Future<T> Function(NovaTransaction) body) async {
    final session = _session;
    for (var attempt = 0; ; attempt++) {
      session.check();
      final tx = NovaTransaction._(session);
      final value = await body(tx);
      session.check();
      try {
        await tx._commit(tx._reads);
        return value;
      } on FirebaseException catch (error) {
        // Only an explicit version conflict is safe to replay. In particular,
        // an interrupted response may already have committed its increments.
        if (error.code != 'aborted' || attempt == 4) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 25 << attempt));
      }
    }
  }
}

void _validatePath(String path, {required bool document}) {
  final parts = path.split('/');
  if (parts.length.isEven != document || parts.any(_invalidSegment)) {
    throw _failure('invalid-argument', 'invalid_path');
  }
}

bool _invalidSegment(String part) =>
    part.isEmpty || part == '.' || part == '..' || part.contains('/');

String _child(String path, String id) {
  if (_invalidSegment(id)) throw _failure('invalid-argument', 'invalid_path');
  return '$path/$id';
}

final class NovaField {
  const NovaField._(this._op, [this._value]);

  static const documentId = '__name__';
  static NovaField serverTimestamp() => const NovaField._('now');
  static NovaField delete() => const NovaField._('delete');
  static NovaField increment(num value) => NovaField._('increment', value);
  static NovaField arrayUnion(List values) => NovaField._('union', values);
  static NovaField arrayRemove(List values) => NovaField._('remove', values);

  final String _op;
  final Object? _value;

  _Data toJson() => {r'$op': _op, if (_value != null) 'value': _value};
}

final class NovaDocument {
  const NovaDocument._(this._session, this.path);

  final _Session _session;
  final String path;
  String get id => path.substring(path.lastIndexOf('/') + 1);
  NovaCollection get parent =>
      NovaCollection._(_session, path.substring(0, path.lastIndexOf('/')));

  NovaCollection collection(String name) =>
      NovaCollection._(_session, _child(path, name));

  Future<NovaSnapshot> get({bool serverOnly = false}) async {
    final response = await _session.read({
      'path': path,
    }, serverOnly: serverOnly);
    return NovaSnapshot._from(this, response);
  }

  Stream<NovaSnapshot> snapshots({bool serverOnly = false}) => _session
      .watch({'path': path}, serverOnly: serverOnly)
      .map((response) => NovaSnapshot._from(this, response));

  Future<void> set(_Data data, {bool merge = false}) =>
      (NovaBatch._(_session)..set(this, data, merge: merge)).commit();
  Future<void> update(_Data data) =>
      (NovaBatch._(_session)..update(this, data)).commit();
  Future<void> delete() => (NovaBatch._(_session)..delete(this)).commit();
}

final class NovaCollection extends NovaQuery {
  NovaCollection._(_Session session, String path)
    : super._(session, {'path': path});

  static const _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  static final _random = Random.secure();

  NovaDocument? get parent {
    final separator = path.lastIndexOf('/');
    return separator < 0
        ? null
        : NovaDocument._(_session, path.substring(0, separator));
  }

  NovaDocument doc([String? id]) {
    id ??= String.fromCharCodes(
      List.generate(
        20,
        (_) => _alphabet.codeUnitAt(_random.nextInt(_alphabet.length)),
        growable: false,
      ),
    );
    return NovaDocument._(_session, _child(path, id));
  }

  Future<NovaDocument> add(_Data data) async {
    final ref = doc();
    await ref.set(data);
    return ref;
  }
}

base class NovaQuery {
  const NovaQuery._(this._session, this._spec);

  final _Session _session;
  final _Data _spec;
  String get path => _spec['path'] as String;

  NovaQuery _with(String key, Object value) =>
      NovaQuery._(_session, {..._spec, key: value});

  NovaQuery where(
    String field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? arrayContains,
    Iterable? arrayContainsAny,
    Iterable? whereIn,
  }) {
    final filters = [
      if (isEqualTo != null) [field, '==', isEqualTo],
      if (isNotEqualTo != null) [field, '!=', isNotEqualTo],
      if (isGreaterThan != null) [field, '>', isGreaterThan],
      if (isGreaterThanOrEqualTo != null) [field, '>=', isGreaterThanOrEqualTo],
      if (isLessThan != null) [field, '<', isLessThan],
      if (isLessThanOrEqualTo != null) [field, '<=', isLessThanOrEqualTo],
      if (arrayContains != null) [field, 'array-contains', arrayContains],
      if (arrayContainsAny != null)
        [field, 'array-contains-any', arrayContainsAny.toList(growable: false)],
      if (whereIn != null) [field, 'in', whereIn.toList(growable: false)],
    ];
    if (filters.length != 1)
      throw _failure('invalid-argument', 'invalid_filter');
    return _with('where', [...?_spec['where'] as List?, filters.single]);
  }

  List<List<String>> get _order => _spec['order'] ?? const <List<String>>[];

  NovaQuery orderBy(String field, {bool descending = false}) =>
      _with('order', <List<String>>[
        ..._order,
        [field, descending ? 'desc' : 'asc'],
      ]);

  NovaQuery limit(int size) => _with('limit', size);
  NovaQuery startAt(List<Object?> values) => _with('startAt', values);
  NovaQuery endAt(List<Object?> values) => _with('endAt', values);
  NovaQuery startAfter(List<Object?> values) => _with('startAfter', values);

  NovaQuery startAfterDocument(NovaRow row) {
    if (_session != row.reference._session ||
        path != row.reference.parent.path) {
      throw _failure('invalid-argument', 'invalid_cursor');
    }
    // A timestamp alone would skip the rest of a group with identical times.
    final ordered = _order.any((part) => part.first == NovaField.documentId)
        ? this
        : orderBy(
            NovaField.documentId,
            descending: _order.lastOrNull?.last == 'desc',
          );
    return ordered.startAfter([
      for (final part in ordered._order)
        part.first == NovaField.documentId ? row.id : row.get(part.first),
    ]);
  }

  Future<int> count() async =>
      _count(await _session.post({..._spec, 'count': true}));

  Stream<int> countSnapshots() => _session
      .watch({..._spec, 'count': true}, serverOnly: true)
      .map(_count)
      .distinct();

  static int _count(_Result response) {
    final count = response.result['count'];
    if (count is! int || count < 0) throw _failure('data-loss');
    return count;
  }

  Future<NovaPage> get({bool serverOnly = false}) async {
    final result = await _session.read(_spec, serverOnly: serverOnly);
    return NovaPage._(_session, result, const []);
  }

  Stream<NovaPage> snapshots({bool serverOnly = false}) =>
      Stream.multi((listener) {
        List<NovaRow> previous = const [];
        final subscription = _session
            .watch(_spec, serverOnly: serverOnly)
            .listen(
              (result) {
                final page = NovaPage._(_session, result, previous);
                previous = page.docs;
                listener.addSync(page);
              },
              onError: listener.addErrorSync,
              onDone: listener.closeSync,
            );
        listener.onCancel = subscription.cancel;
        listener.onPause = subscription.pause;
        listener.onResume = subscription.resume;
      });
}

base class NovaSnapshot {
  const NovaSnapshot._(this.reference, this._raw, this.fromCache);

  factory NovaSnapshot._from(NovaDocument reference, _Result result) {
    return NovaSnapshot._(reference, result.docs.singleOrNull, result.cached);
  }

  final NovaDocument reference;
  final _Data? _raw;
  final bool fromCache;
  String get id => reference.id;
  bool get exists => _raw != null;
  String? get _version => _raw?['version'] as String?;
  _Data? data() => _raw?['data'] as _Data?;
}

final class NovaRow extends NovaSnapshot {
  NovaRow._(_Session session, _Data row, bool cached)
    : super._(NovaDocument._(session, row['path'] as String), row, cached);

  @override
  _Data data() => super.data()!;

  dynamic get(String field) {
    dynamic value = data();
    for (final key in field.split('.')) {
      value = value[key];
    }
    return value;
  }
}

enum NovaChangeType { added, modified, removed }

typedef NovaChange = ({NovaChangeType type, NovaRow doc});

final class NovaPage {
  NovaPage._(_Session session, _Result response, this._previous)
    : fromCache = response.cached,
      docs = List.unmodifiable([
        for (final row in response.docs)
          NovaRow._(session, row, response.cached),
      ]);

  final List<NovaRow> docs;
  List<NovaRow> _previous;
  final bool fromCache;
  int get size => docs.length;
  late final List<NovaChange> docChanges = _diff();

  List<NovaChange> _diff() {
    final before = {for (final doc in _previous) doc.id: doc};
    _previous = const [];
    final changes = <NovaChange>[];
    for (final doc in docs) {
      final old = before.remove(doc.id);
      if (old == null) {
        changes.add((type: NovaChangeType.added, doc: doc));
      } else if (old._version != doc._version ||
          !const DeepCollectionEquality().equals(old.data(), doc.data())) {
        changes.add((type: NovaChangeType.modified, doc: doc));
      }
    }
    for (final doc in before.values) {
      changes.add((type: NovaChangeType.removed, doc: doc));
    }
    return changes;
  }
}

sealed class _Writes {
  _Writes(this._session);

  final _Session _session;
  final _writes = <_Data>[];
  bool _closed = false;

  void _check(NovaDocument ref) {
    if (_closed) throw StateError('batch_already_committed');
    if (ref._session != _session) throw _failure('unauthenticated');
  }

  void set(NovaDocument ref, _Data data, {bool merge = false}) {
    _check(ref);
    _writes.add({
      'op': 'set',
      'path': ref.path,
      'data': data,
      if (merge) 'merge': true,
    });
  }

  void update(NovaDocument ref, _Data data) {
    _check(ref);
    _writes.add({'op': 'update', 'path': ref.path, 'data': data});
  }

  void delete(NovaDocument ref) {
    _check(ref);
    _writes.add({'op': 'delete', 'path': ref.path});
  }

  Future<void> _commit(Map<String, NovaSnapshot> reads) async {
    if (_closed) throw StateError('batch_already_committed');
    _closed = true;
    if (_writes.isEmpty && reads.length < 2) return;
    final response = await _session.post({
      'writes': _writes,
      if (reads.isNotEmpty)
        'reads': [
          for (final entry in reads.entries)
            {'path': entry.key, 'version': entry.value._version},
        ],
    });
    if (response.result['ok'] != true) throw _failure('data-loss');
    _session.invalidate(_writes);
  }
}

final class NovaBatch extends _Writes {
  NovaBatch._(super.session);

  Future<void> commit() => _commit(const {});
}

final class NovaTransaction extends _Writes {
  NovaTransaction._(super.session);

  final _reads = <String, NovaSnapshot>{};

  Future<NovaSnapshot> get(NovaDocument ref) async {
    _check(ref);
    if (_writes.isNotEmpty) throw StateError('transaction_reads_after_writes');
    final previous = _reads[ref.path];
    if (previous != null) return previous;
    final snapshot = await ref.get(serverOnly: true);
    return _reads[ref.path] ??= snapshot;
  }
}
