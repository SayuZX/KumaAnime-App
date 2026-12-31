import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaMemberEndpoint;
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

typedef _Map = Map<String, dynamic>;

class _User extends Fake implements User {
  _User(this.uid, {this.isAnonymous = false});

  @override
  final String uid;
  @override
  final bool isAnonymous;
  int refreshes = 0;
  Completer<String?>? pending;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    if (forceRefresh) refreshes++;
    if (pending case final waiting?) return waiting.future;
    return 'test-$uid-$refreshes';
  }
}

class _Auth extends Fake implements FirebaseAuth {
  final changes = StreamController<User?>.broadcast(sync: true);
  @override
  _User? currentUser = _User('alice');

  @override
  Stream<User?> userChanges() => changes.stream;

  void switchTo(_User? user) {
    currentUser = user;
    changes.add(user);
  }
}

class _Socket extends Fake implements WebSocket {
  final incoming = StreamController<String>();
  final sent = <_Map>[];
  @override
  int? closeCode;
  @override
  Duration? pingInterval;

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => incoming.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  void add(dynamic frame) => sent.add(jsonDecode(frame as String) as _Map);

  @override
  Future<void> close([int? code, String? reason]) {
    closeCode ??= code;
    return incoming.close();
  }

  void publish(int id, List<_Map> docs) => incoming.add(
    jsonEncode({
      'id': id,
      'result': {'docs': docs},
    }),
  );
}

_Map _row(String path, String version, _Map data) => {
  'path': path,
  'version': version,
  'data': data,
};

http.Response _reply(_Map result) =>
    http.Response.bytes(utf8.encode(jsonEncode({'result': result})), 200);

Matcher _code(String code) =>
    throwsA(isA<FirebaseException>().having((e) => e.code, 'code', code));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});
  late _Auth auth;
  late NovaStore db;
  late List<_Socket> sockets;
  late Future<http.Response> Function(_Map data) handle;
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('nova-db-');
    Hive.init(directory.path);
    auth = _Auth();
    sockets = [];
    db = NovaStore(
      auth: auth,
      client: () => MockClient((request) {
        expect(request.url, novaMemberEndpoint('data'));
        expect(request.followRedirects, isFalse);
        expect(
          request.headers['authorization'],
          'Bearer test-${auth.currentUser!.uid}-0',
        );
        return handle(jsonDecode(utf8.decode(request.bodyBytes)) as _Map);
      }),
      connect: (endpoint, headers) async {
        expect(endpoint, novaMemberEndpoint('live').replace(scheme: 'wss'));
        expect(headers['authorization'], 'Bearer test-alice-${sockets.length}');
        final socket = _Socket();
        sockets.add(socket);
        return socket;
      },
    );
  });

  tearDown(() async {
    await db.close();
    await auth.changes.close();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('concurrent token refreshes share one request without crossing guest upgrades or keeping stale credentials', () async {
    final member = auth.currentUser!;
    final pending = member.pending = Completer<String?>();
    final refresh = SessionTokens.read(member, refresh: true);
    final concurrent = SessionTokens.read(member, refresh: true);
    final read = SessionTokens.read(member);
    final guest = _User(member.uid, isAnonymous: true);
    expect(await SessionTokens.read(guest), 'test-alice-0');
    expect(member.refreshes, 1);
    pending.complete('issued');
    expect(await Future.wait([refresh, concurrent, read]), ['issued', 'issued', 'issued']);
    member.pending = null;
    expect(await SessionTokens.read(member, refresh: true), 'test-alice-2');
  });

  test('CAS retries reload versions, including absent documents, and rederive writes', () async {
    final room = db.doc('chats/room');
    final message = room.collection('messages').doc('first');
    var commits = 0;
    handle = (body) async {
      if (body['path'] == room.path) {
        return _reply({
          'docs': [
            _row(room.path, 'v$commits', {'unread': 10 + commits}),
          ],
        });
      }
      if (body['path'] == message.path) return _reply({'docs': []});
      expect(body['reads'], [
        {'path': room.path, 'version': 'v$commits'},
        {'path': message.path, 'version': null},
      ]);
      final writes = body['writes'] as List;
      expect(writes[0]['data'], {
        'unread': 11 + commits,
        'at': {r'$op': 'now'},
        'hiddenFor': {
          r'$op': 'union',
          'value': ['alice'],
        },
      });
      if (commits++ == 0)
        return http.Response('{"error":{"code":"aborted"}}', 409);
      return _reply({'ok': true});
    };
    final count = await db.runTransaction((tx) async {
      final next = ((await tx.get(room)).data()!['unread'] as int) + 1;
      if ((await tx.get(message)).exists) throw StateError('duplicate');
      tx.update(room, {
        'unread': next,
        'at': NovaField.serverTimestamp(),
        'hiddenFor': NovaField.arrayUnion(['alice']),
      });
      tx.set(message, {'text': 'hello'});
      return next;
    });
    expect(count, 12);
    expect(commits, 2);
  });

  test('a lost commit reply never replays an increment', () async {
    var commits = 0;
    handle = (_) async {
      commits++;
      throw const SocketException('offline');
    };
    await expectLater(
      db.runTransaction<void>((tx) async {
        tx.update(db.doc('anime_social/title'), {
          'likes': NovaField.increment(1),
        });
      }),
      _code('unavailable'),
    );
    expect(commits, 1);
  });

  test(
    'paging retains the document ID for equal nanosecond sort values',
    () async {
      const stamp = {
        r'$time': [1770000000, 123456789],
      };
      final query = db
          .collection('nchat_directory')
          .orderBy('lastMessageAt', descending: true)
          .limit(1);
      handle = (body) async {
        final second = body.containsKey('startAfter');
        if (second) {
          expect(body['order'], [
            ['lastMessageAt', 'desc'],
            ['__name__', 'desc'],
          ]);
          expect(body['startAfter'], [stamp, 'b']);
        }
        return _reply({
          'docs': [
            _row('nchat_directory/${second ? 'a' : 'b'}', 'v1', {
              'lastMessageAt': stamp,
              'title': 'Pagi · 日本語',
            }),
          ],
        });
      };
      final first = (await query.get(serverOnly: true)).docs.single;
      expect(first.data()['title'], 'Pagi · 日本語');
      expect(first.data()['lastMessageAt'], Timestamp(1770000000, 123456789));
      final next = await query.startAfterDocument(first).get(serverOnly: true);
      expect(next.docs.single.id, 'a');
    },
  );

  test('calendar stays available offline without caching private config', () async {
    const key = 'app_config/nova_seasonal';
    const private = 'app_config/nova_badges';
    handle = (query) async => _reply({
      'docs': [_row(query['path'] as String, 'v1', {'zone': 'WITA'})],
    });
    await db.doc(key).get();
    await db.doc(private).get();
    handle = (_) async => throw const SocketException('offline');
    final cached = await db.doc(key).get();
    expect(cached.fromCache, isTrue);
    expect(cached.data()?['zone'], 'WITA');
    await expectLater(db.doc(private).get(), _code('unavailable'));
    auth.switchTo(_User('bob'));
    await expectLater(db.doc(key).get(), _code('unavailable'));
  });

  test(
    'offline results require the same account, credentials and query',
    () async {
      const path = 'nchat_directory';
      NovaQuery query() =>
          db.collection(path).where('kind', isEqualTo: 'group').limit(20);
      handle = (_) async => _reply({
        'docs': [
          _row('$path/r', 'v1', {
            'createdAt': {
              r'$time': [123, 456],
            },
          }),
        ],
      });
      await query().get();
      handle = (_) async => throw const SocketException('offline');
      final cached = await query().get();
      expect(cached.fromCache, isTrue);
      expect(cached.docs.single.get('createdAt'), Timestamp(123, 456));
      await expectLater(query().get(serverOnly: true), _code('unavailable'));
      await expectLater(query().limit(21).get(), _code('unavailable'));
      auth.switchTo(_User('bob'));
      await expectLater(query().get(), _code('unavailable'));
      auth.switchTo(_User('alice', isAnonymous: true));
      await expectLater(query().get(), _code('unavailable'));
      auth.switchTo(_User('alice'));
      handle = (_) async =>
          http.Response('{"error":{"code":"permission-denied"}}', 403);
      await expectLater(query().get(), _code('permission-denied'));
      handle = (_) async => throw const SocketException('offline');
      await expectLater(query().get(), _code('unavailable'));
    },
  );

  test(
    'guest login resolves a handle without a general profile read',
    () async {
      auth.switchTo(_User('guest', isAnonymous: true));
      handle = (data) async {
        expect(data, {'handle': 'reader'});
        return _reply({'email': 'reader@example.test'});
      };
      expect(await db.lookupEmail('reader'), 'reader@example.test');
    },
  );

  test('pausing chat sync keeps call and profile watches live and resumes without replaying stale frames', () async {
    final paused = NChatUsage.instance.syncPaused;
    addTearDown(() => paused.value = false);
    final messages = <NovaSnapshot>[];
    final calls = <NovaSnapshot>[];
    final profiles = <NovaSnapshot>[];
    final a = db.doc('chats/one').snapshots().listen(messages.add);
    final b = db.doc('calls/two').snapshots().listen(calls.add);
    final c = db.doc('users/alice').snapshots().listen(profiles.add);
    await pumpEventQueue();
    final socket = sockets.single;
    int id(String path) =>
        socket.sent.firstWhere((row) => row['watch']['path'] == path)['id']
            as int;
    final chat = id('chats/one');
    final call = id('calls/two');
    final profile = id('users/alice');
    paused.value = true;
    expect(socket.sent.last, {'id': chat, 'cancel': true});
    socket.publish(chat, [_row('chats/one', 'v1', {})]);
    socket.publish(call, [_row('calls/two', 'v1', {})]);
    socket.publish(profile, [_row('users/alice', 'v1', {})]);
    await pumpEventQueue();
    expect(messages, isEmpty);
    expect(calls.single.exists, isTrue);
    expect(profiles.single.exists, isTrue);
    paused.value = false;
    expect(socket.sent.last['watch']['path'], 'chats/one');
    socket.publish(chat, [
      _row('chats/one', 'v2', {'title': 'Updated'}),
    ]);
    await pumpEventQueue();
    expect(messages.single.data()?['title'], 'Updated');
    await a.cancel();
    await b.cancel();
    await c.cancel();
  });
  test('a cancelled token request cannot delay the next subscription or open a second socket', () async {
    final user = auth.currentUser!;
    final lookup = user.pending = Completer<String?>();
    final a = db
        .doc('calls/first')
        .snapshots(serverOnly: true)
        .listen((_) => fail('cancelled call'));
    await pumpEventQueue();
    await a.cancel();
    user.pending = null;
    final b = db.doc('calls/second').snapshots(serverOnly: true).listen((_) {});
    await pumpEventQueue();
    expect(sockets.single.sent.single['watch']['path'], 'calls/second');
    lookup.complete('late');
    await pumpEventQueue();
    expect(sockets, hasLength(1));
    await b.cancel();
  });

  test(
    'a late socket upgrade is closed when the history view leaves',
    () async {
      final opening = Completer<WebSocket>();
      final started = Completer<void>();
      final store = NovaStore(
        auth: auth,
        connect: (_, _) {
          started.complete();
          return opening.future;
        },
      );
      addTearDown(store.close);
      final sub = store
          .doc('calls/first')
          .snapshots(serverOnly: true)
          .listen((_) => fail('cancelled call'));
      await started.future;
      await sub.cancel();
      final lateSocket = _Socket();
      opening.complete(lateSocket);
      await pumpEventQueue();
      expect(lateSocket.incoming.isClosed, isTrue);
      expect(lateSocket.sent, isEmpty);
    },
  );

  test(
    'a removed watch cannot receive late data after a session change',
    () async {
      final events = <NovaSnapshot>[];
      final done = Completer<void>();
      db
          .doc('users/alice')
          .snapshots()
          .listen(events.add, onDone: done.complete);
      await pumpEventQueue();
      final socket = sockets.single;
      final id = socket.sent.single['id'] as int;
      socket.publish(id, [
        _row('users/alice', 'v1', {'private': true}),
      ]);
      auth.switchTo(_User('bob'));
      await done.future;
      expect(events, isEmpty);
      expect(socket.incoming.isClosed, isTrue);
    },
  );
  test(
    'in-flight reads, guest upgrades and old writes cannot cross sessions',
    () async {
      final response = Completer<http.Response>();
      final sent = Completer<void>();
      handle = (_) {
        sent.complete();
        return response.future;
      };
      final first = db.doc('users/alice');
      final pending = first.get();
      await sent.future;
      auth.switchTo(_User('bob', isAnonymous: true));
      response.complete(
        _reply({
          'docs': [
            _row(first.path, 'v1', {'name': 'Alice'}),
          ],
        }),
      );
      await expectLater(pending, _code('unauthenticated'));
      await expectLater(
        first.update({'name': 'Changed'}),
        _code('unauthenticated'),
      );
      final guest = db.doc('users/bob');
      auth.switchTo(_User('bob'));
      await expectLater(guest.get(), _code('unauthenticated'));
      auth.switchTo(null);
      await expectLater(db.lookupEmail('name'), _code('unauthenticated'));
    },
  );

  test(
    'shared socket replays late listeners and diffs rows across token renewal',
    () async {
      final pages = <NovaPage>[];
      final users = <NovaSnapshot>[];
      final calls = db
          .collection('calls')
          .where('calleeId', isEqualTo: 'alice');
      final a = calls.snapshots().listen(pages.add);
      final b = db.doc('users/alice').snapshots().listen(users.add);
      await pumpEventQueue();
      final socket = sockets.single;
      expect(socket.sent, hasLength(2));
      final id = socket.sent.first['id'] as int;
      final userId = socket.sent.last['id'] as int;
      socket.publish(id, [
        _row('calls/one', 'v1', {}),
        _row('calls/two', 'v1', {}),
      ]);
      socket.publish(userId, []);
      await pumpEventQueue();
      expect(users.single.exists, isFalse);
      final replay = await calls.snapshots().first;
      expect(replay.docs.map((row) => row.id), ['one', 'two']);
      expect(socket.sent, hasLength(2));
      await socket.close(4001);
      await pumpEventQueue();
      expect(auth.currentUser!.refreshes, 1);
      final renewed = sockets.last;
      expect(renewed.sent, hasLength(2));
      renewed.publish(id, [
        _row('calls/two', 'v2', {}),
        _row('calls/three', 'v1', {}),
      ]);
      await pumpEventQueue();
      expect(
        {
          for (final change in pages.last.docChanges)
            change.doc.id: change.type,
        },
        {
          'one': NovaChangeType.removed,
          'two': NovaChangeType.modified,
          'three': NovaChangeType.added,
        },
      );
      await a.cancel();
      expect(renewed.sent.last, {'id': id, 'cancel': true});
      expect(renewed.incoming.isClosed, isFalse);
      await b.cancel();
      expect(renewed.incoming.isClosed, isTrue);
    },
  );

  test('message deltas order insertions, edits and redactions; rejoin starts from a full snapshot', () async {
    final pages = <NovaPage>[];
    const path = 'chats/group/messages';
    final query = db.collection(path).orderBy('createdAt', descending: true).limit(30);
    final sub = query.snapshots().listen(pages.add);
    await pumpEventQueue();
    final socket = sockets.single;
    final id = socket.sent.single['id'] as int;
    socket.publish(id, [
      _row('$path/a', '1', {'text': 'old'}),
      _row('$path/b', '1', {'text': 'untouched'}),
      _row('$path/c', '1', {'text': 'deleted'}),
    ]);
    socket.incoming.add(jsonEncode({
      'id': id,
      'delta': [
        _row('$path/d', '1', {'text': 'new'}),
        _row('$path/a', '1', {'deleted': true}),
        1,
      ],
    }));
    await pumpEventQueue();
    expect(pages.last.docs.map((row) => row.id), ['d', 'a', 'b']);
    expect(pages.last.docs[1].data(), {'deleted': true});
    expect(pages.last.docs[2].data()['text'], 'untouched');
    expect(pages.last.docChanges.map((change) => change.doc.id), ['d', 'a', 'c']);
    expect((await query.snapshots().first).docs.first.id, 'd');
    await socket.close(4001);
    await pumpEventQueue();
    sockets.last.publish(id, [_row('$path/e', '2', {'text': 'after reconnect'})]);
    await pumpEventQueue();
    expect(pages.last.docs.single.id, 'e');
    await sub.cancel();
  });

  test(
    'privacy-only projections invalidate rows without a version change',
    () async {
      final pages = <NovaPage>[];
      final watch = db
          .collection('users')
          .where('__name__', whereIn: ['bob'])
          .snapshots()
          .listen(pages.add);
      await pumpEventQueue();
      final socket = sockets.single;
      final id = socket.sent.single['id'] as int;
      socket.publish(id, [
        _row('users/bob', 'same', {'avatar': 'visible'}),
      ]);
      socket.publish(id, [_row('users/bob', 'same', {})]);
      await pumpEventQueue();
      expect(pages.last.docChanges.single.type, NovaChangeType.modified);
      expect(pages.last.docChanges.single.doc.data(), isEmpty);
      await watch.cancel();
    },
  );

  test(
    'friend counts watch aggregates without downloading profile rows',
    () async {
      final counts = <int>[];
      final sub = db
          .collection('users/alice/friends')
          .where('status', isEqualTo: 'accepted')
          .countSnapshots()
          .listen(counts.add);
      await pumpEventQueue();
      final socket = sockets.single;
      final request = socket.sent.single;
      expect(request['watch']['count'], true);
      for (final count in [0, 3]) {
        socket.incoming.add(
          jsonEncode({
            'id': request['id'],
            'result': {'docs': [], 'count': count},
          }),
        );
      }
      await pumpEventQueue();
      expect(counts, [0, 3]);
      await sub.cancel();
    },
  );
  test('presence expiry does not require disclosure of last seen', () {
    final until = DateTime.utc(2026, 6, 20, 5);
    expect(
      nchatOnlineUntil({
        'online': true,
        'onlineUntil': Timestamp.fromDate(until),
      })?.toUtc(),
      until,
    );
  });

  test('redial accepts both historic and current call room fields', () {
    expect(
      CallDoc.fromMap({'chatId': 'direct', 'convId': 'stale'}, 'x').convId,
      'direct',
    );
    expect(CallDoc.fromMap({'convId': 'historic'}, 'x').convId, 'historic');
  });
}
