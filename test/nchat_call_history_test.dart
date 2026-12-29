import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/features/nchat/calls/history/call_record.dart';
import 'package:kumaanime/features/nchat/calls/history/history_cache.dart';

void main() {
  final origin = DateTime.utc(2026, 4, 15, 10);
  DateTime minute(int index) => origin.add(Duration(minutes: index));

  CallRecord row(
    String id,
    int time, {
    CallLane lane = CallLane.incoming,
    CallStatus status = CallStatus.missed,
    CallType type = CallType.voice,
    int? answered,
    int? ended,
  }) => CallRecord.parse('me', lane, id, {
    'callerId': lane == CallLane.incoming ? 'peer' : 'me',
    'calleeId': lane == CallLane.incoming ? 'me' : 'peer',
    'convId': 'chat',
    if (lane == CallLane.room) ...{'roomId': 'group', 'title': 'Book club'},
    'type': type.name,
    'status': status.name,
    'createdAt': Timestamp.fromDate(minute(time)),
    if (answered != null) 'answeredAt': minute(answered).toIso8601String(),
    if (ended != null) 'endedAt': minute(ended).millisecondsSinceEpoch,
  })!;

  test('history removal survives relaunch without hiding the other account, live sessions or another lane', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final first = HistoryCache('me');
    final second = HistoryCache('me');
    await Future.wait([
      first.remove([
        row('same', 1),
        row('active', 2, status: CallStatus.ongoing),
      ]),
      second.remove([row('extra', 3, lane: CallLane.room)]),
    ]);
    final hidden = await HistoryCache('me').removed();
    expect(hidden, {'direct:same', 'room:extra'});
    expect(await HistoryCache('other').removed(), isEmpty);
    expect(hidden, isNot(contains(row('same', 1, lane: CallLane.room).key)));
  });

  test('only adjacent calls with the same result, direction, medium and local day are grouped', () {
    final groups = groupCalls([
      row('live', 7, status: CallStatus.ringing),
      row('a', 6),
      row('b', 5),
      row('out', 4, lane: CallLane.outgoing),
      row('v', 3, type: CallType.video),
      row('m', 2),
      row('cancel', 1, status: CallStatus.cancelled),
      row('yesterday', -1440, status: CallStatus.cancelled),
    ]);
    expect(groups.map((g) => g.map((r) => r.id).join(',')), [
      'live',
      'a,b',
      'out',
      'v',
      'm',
      'cancel',
      'yesterday',
    ]);
  });

  test('legacy calls without participants use the actual caller and callee, never another account', () {
    final data = {
      'callerId': 'a',
      'calleeId': 'b',
      'chatId': 'old-room',
      'type': 'video',
      'status': 'cancelled',
      'callerName': 'Hana',
      'createdAt': minute(2).millisecondsSinceEpoch ~/ 1000,
    };
    final incoming = CallRecord.parse('b', CallLane.incoming, '1', data)!;
    final outgoing = CallRecord.parse('a', CallLane.outgoing, '1', data)!;
    expect(incoming.peer, 'a');
    expect(incoming.title, 'Hana');
    expect(incoming.created!.isAtSameMomentAs(minute(2)), isTrue);
    expect(incoming.conversationId, 'old-room');
    expect(incoming.matches(HistoryFilter.missed), isTrue);
    expect(incoming.matches(HistoryFilter.video), isTrue);
    expect(outgoing.peer, 'b');
    expect(outgoing.title, isEmpty);
    expect(outgoing.matches(HistoryFilter.missed), isFalse);
    expect(CallRecord.parse('a', CallLane.incoming, '1', data), isNull);
    expect(
      CallRecord.parse('someoneElse', CallLane.outgoing, '1', data),
      isNull,
    );
  });

  test('a cached history row cannot retain WebRTC signaling, credentials or profile URLs', () {
    final data = {
      'callerId': 'me',
      'calleeId': 'peer',
      'convId': 'chat',
      'offer': {'sdp': 'private'},
      'answer': {'sdp': 'private'},
      'candidate': 'private',
      'callerAvatar': 'https://example.com/private',
      'status': 'ended',
      'createdAt': minute(1),
      'answeredAt': minute(2),
      'endedAt': minute(5),
    };
    final call = CallRecord.parse('me', CallLane.outgoing, 'call', data)!;
    final cached = call.forCache('me', peerName: 'Maya');
    expect(cached.toString(), isNot(contains('private')));
    final restored = CallRecord.parse('me', CallLane.outgoing, 'call', cached)!;
    expect(restored.title, 'Maya');
    expect(restored.peer, 'peer');
    expect(restored.duration(), const Duration(minutes: 3));
    expect(CallRecord.parse('peer', CallLane.outgoing, 'call', cached), isNull);
  });

  test('elapsed time starts at answer, never includes ring time or negative clock skew', () {
    final ongoing = row('active', 0, status: CallStatus.ongoing, answered: 3);
    expect(ongoing.duration(now: minute(8)), const Duration(minutes: 5));
    expect(ongoing.duration(now: minute(2)), isNull);
    expect(
      row(
        'skew',
        0,
        status: CallStatus.ended,
        answered: 3,
        ended: 2,
      ).duration(),
      isNull,
    );
    expect(row('missed', 0, ended: 2).duration(now: minute(9)), isNull);
    final long = row(
      'long',
      0,
      status: CallStatus.ended,
      answered: 2,
      ended: 6100,
    );
    expect(long.duration(), const Duration(minutes: 6098));
  });

  test('reading one missed call does not dismiss a sibling or an unanswered outgoing call', () {
    final a = row('a', 1, ended: 2);
    final b = row('b', 2, ended: 3);
    final next = MissedReads(0, const []).mark(b);
    final reads = MissedReads(0, next['readMissedCalls'] as List<String>);
    expect(reads.unread(a), isTrue);
    expect(reads.unread(b), isFalse);
    expect(
      reads.unread(row('declined', 4, status: CallStatus.declined)),
      isFalse,
    );
    expect(reads.unread(row('out', 4, lane: CallLane.outgoing)), isFalse);
    final patch = reads.markAll([a, b]);
    final seen = MissedReads(
      patch['callHistoryReadThrough'] as int,
      patch['readMissedCalls'] as List<String>,
    );
    expect(seen.unread(a), isFalse);
    expect(seen.unread(b), isFalse);
    expect(seen.unread(row('rangEarlier', 1, ended: 4)), isTrue);
  });

  test('a stale mark-all cannot rewind a newer receipt or discard unseen-page exceptions', () {
    final newest = minute(9).millisecondsSinceEpoch;
    final patch = MissedReads(newest, ['other-page']).markAll([row('old', 1)]);
    expect(patch['callHistoryReadThrough'], newest);
    expect(patch['readMissedCalls'], ['other-page']);
  });

  test('live window rollovers preserve displaced rows and ignore a stale overlapping fetch', () {
    final window = CallWindow();
    window.replaceHead([row('d', 2), row('c', 2)], full: true);
    window.append([row('b', 2), row('a', 1)]);
    final active = row('e', 3, status: CallStatus.ongoing);
    window.replaceHead([active, row('d', 2)], full: true);
    final ended = row('e', 3, status: CallStatus.ended, answered: 3, ended: 4);
    window.replaceHead([ended, row('d', 2)], full: true);
    window.append([active, row('d', 2), row('c', 2), row('b', 2)]);
    final sorted = CallWindow.merge([window]);
    expect(sorted.map((r) => r.id), ['e', 'd', 'c', 'b', 'a']);
    expect(sorted.first.duration(), const Duration(minutes: 1));
    window.replaceHead([row('e', 3)], full: false);
    expect(CallWindow.merge([window]).map((r) => r.id), ['e']);
  });

  test(
    'disconnected pages restart after a burst and do not leave a hidden gap',
    () {
      final window = CallWindow();
      window.replaceHead([row('b', 2), row('a', 1)], full: true);
      window.append([row('older', 0)]);
      expect(
        window.replaceHead([row('g', 7), row('f', 6)], full: true),
        isFalse,
      );
      expect(window.rows.map((item) => item.id), ['g', 'f']);
    },
  );

  test('mixed history deduplicates by call path rather than conversation or timestamp', () {
    final group = row(
      'same',
      2,
      lane: CallLane.room,
      status: CallStatus.ended,
      type: CallType.video,
      answered: 2,
      ended: 3,
    );
    final a = CallWindow()..head = [row('same', 2), row('another', 1)];
    final b = CallWindow()..head = [row('same', 2, lane: CallLane.outgoing)];
    final c = CallWindow()..head = [group];
    final mixed = CallWindow.merge([a, b, c]);
    expect(mixed.map((r) => r.key), [
      'direct:same',
      'room:same',
      'direct:another',
    ]);
    expect(group.peer, isEmpty);
    expect(group.matches(HistoryFilter.incoming), isFalse);
    expect(group.matches(HistoryFilter.video), isTrue);
    expect(group.matches(HistoryFilter.group), isTrue);
    expect(group.duration(), const Duration(minutes: 1));
  });
}
