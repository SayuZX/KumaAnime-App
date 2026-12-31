import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';

final _time = DateTime.utc(2026, 3, 2);
String _id(int number) => number.toString().padLeft(6, '0');

ChatMessage _row(
  int number, {
  String text = '',
  String reply = '',
  bool hidden = false,
  bool deleted = false,
}) => ChatMessage(
  id: _id(number),
  senderId: number.isEven ? 'peer' : 'reader',
  createdAt: _time,
  text: text,
  replyToId: reply,
  hiddenFor: hidden ? const ['reader'] : const [],
  deleted: deleted,
);

typedef _Query = ({
  ChatCursor? after,
  ChatCursor? through,
  StreamController<ChatPage> stream,
});

/// All rows share one timestamp. Model startAfter/endAt even when the cursor
/// document has since been deleted, and deliver new subscriptions explicitly.
class _History {
  _History(int count, {this.ascending = false})
    : rows = [for (var i = 0; i < count; i++) _row(ascending ? i + 1 : count - i)];

  final bool ascending;
  final List<ChatMessage> rows;
  final active = <_Query>{};
  final pending = Queue<_Query>();
  int peak = 0;

  Stream<ChatPage> watch(ChatCursor? after, ChatCursor? through) {
    late final _Query query;
    final stream = StreamController<ChatPage>(
      sync: true,
      onListen: () {
        pending.add(query);
        active.add(query);
        peak = math.max(peak, active.length);
      },
      onCancel: () {
        active.remove(query);
      },
    );
    query = (after: after, through: through, stream: stream);
    return stream.stream;
  }

  int _past(ChatCursor cursor) {
    expect(cursor.time, _time);
    var low = 0;
    var high = rows.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final order = rows[middle].id.compareTo(cursor.id);
      if (ascending ? order <= 0 : order >= 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  void send(_Query query) {
    if (!active.contains(query)) return;
    final start = query.after == null ? 0 : _past(query.after!);
    final end = query.through == null
        ? math.min(start + ChatTimeline.pageSize, rows.length)
        : math.min(start + ChatTimeline.windowLimit, _past(query.through!));
    query.stream.add(ChatPage(rows.sublist(start, end), fromCache: false));
  }

  void settle() {
    var remaining = rows.length + 10;
    while (pending.isNotEmpty) {
      if (--remaining < 0) fail('A cursor failed to advance');
      send(pending.removeFirst());
    }
  }

  void refresh() {
    active.toList().forEach(send);
    settle();
  }

  ChatTimeline open() {
    final timeline = ChatTimeline(
      owner: 'reader',
      watch: watch,
      ascending: ascending,
    )..start();
    addTearDown(() {
      timeline.dispose();
      expect(active, isEmpty);
    });
    settle();
    for (var remaining = rows.length; timeline.hasMore; remaining--) {
      if (remaining <= 0) fail('Pagination failed to finish');
      timeline.loadMore();
      settle();
    }
    return timeline;
  }
}

void main() {
  test('10,020 tied rows retain old snapshots and only rewatch mounted history', () {
    final history = _History(10020);
    final timeline = history.open();
    expect(history.peak, lessThanOrEqualTo(6));
    expect(timeline.messages.map((row) => row.id), history.rows.map((row) => row.id));
    expect(timeline.firstUnread(5010), _id(2));
    expect(timeline.indexOf(_id(1)), 10019);
    final previous = timeline.messages;
    final unchanged = timeline.find(_id(5002));
    var notices = 0;
    timeline.addListener(() => notices++);
    history.rows[0] = _row(10020);
    history.refresh();
    expect(notices, 0);
    expect(timeline.messages, same(previous));

    timeline.watchViewport([_id(5001), _id(5002), _id(5003)]);
    history.settle();
    history.rows[10020 - 5001] = _row(5001, text: 'edited', reply: 'missing');
    history.rows[10020 - 5003] = _row(5003, hidden: true);
    history.rows.removeAt(10020 - 5004);
    history.refresh();
    expect(timeline.find(_id(5001))?.text, 'edited');
    expect(notices, 1);
    expect(timeline.missingReplyIds, ['missing']);
    expect(timeline.find(_id(5002)), same(unchanged));
    expect(timeline.hidden(_id(5003)), isTrue);
    expect(timeline.indexOf(_id(5004)), isNull);
    expect(timeline.indexOf(_id(5002)), 10020 - 5002 - 2);
    expect(timeline.firstUnread(5009), _id(2));
    expect(previous[10020 - 5001].text, isEmpty);
    expect(previous.last.id, _id(1));

    timeline.watchViewport([_id(7500)]);
    history.settle();
    expect(timeline.missingReplyIds, isEmpty);
    history.rows[history.rows.indexWhere((row) => row.id == _id(5001))] =
        _row(5001, deleted: true);
    timeline.watchViewport([_id(5001)]);
    history.settle();
    expect(timeline.find(_id(5001))?.deleted, isTrue);
    expect(history.peak, lessThanOrEqualTo(6));
  });

  test('bursts over the server cap bridge every gap, including on reconnect', () {
    final history = _History(95);
    final timeline = history.open();
    timeline.watchViewport([_id(45)]);
    history.settle();
    for (final count in [60, 2451, 3030]) {
      final top = history.rows.length;
      history.rows.insertAll(0, [for (var i = top + count; i > top; i--) _row(i)]);
      if (count == 3030) {
        timeline.start();
        expect(timeline.find(_id(45)), isNotNull);
      }
      if (count == 2451) {
        history.send(history.active.singleWhere((q) => q.after == null));
        expect(timeline.loading && timeline.hasMore, isTrue);
        expect(timeline.find(_id(45)), isNotNull);
        expect(timeline.firstUnread(500), isEmpty);
        history.settle();
      } else {
        history.refresh();
      }
      expect(timeline.messages.map((row) => row.id), history.rows.map((row) => row.id));
      expect(timeline.indexOf(_id(45)), history.rows.length - 45);
      expect(timeline.hasMore, isFalse);
      expect(history.peak, lessThanOrEqualTo(6));
    }
  });

  test('an initially short head keeps its oldest rows after a disjoint burst', () {
    final history = _History(4);
    final timeline = history.open();
    history.rows.insertAll(0, [for (var i = 800; i > 4; i--) _row(i)]);
    history.refresh();
    expect(timeline.messages.map((row) => row.id), history.rows.map((row) => row.id));
    expect(timeline.firstUnread(400), _id(2));
  });

  test('partial caches cannot revive hidden rows or drop the settled page', () {
    final history = _History(145);
    final timeline = history.open();
    timeline.watchViewport([_id(90)]);
    history.settle();
    final page = history.active.singleWhere((query) =>
        query.after?.id == _id(116));
    page.stream.add(ChatPage([_row(90, hidden: true)], fromCache: false, pending: true));
    expect(timeline.hidden(_id(90)), isTrue);
    expect(timeline.indexOf(_id(89)), 55);
    page.stream.add(ChatPage([_row(90)], fromCache: true));
    expect(timeline.hidden(_id(90)), isTrue);
    history.refresh();
    expect(timeline.indexOf(_id(90)), 55);
    expect(timeline.messages.length, 145);
  });

  testWidgets('a scroll into cached history reattaches its live edit stream', (tester) async {
    final history = _History(600);
    final timeline = history.open();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final anchors = <String, BuildContext>{};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: timeline,
          builder: (context, _) {
            final rows = timeline.messages;
            return NChatMessageList(
              room: 'chat',
              owner: 'reader',
              controller: scroll,
              messages: rows,
              pending: const [],
              loading: timeline.loading,
              indexOf: timeline.indexOf,
              onViewport: timeline.watchViewport,
              pendingBuilder: (_, _, _) => throw StateError('No staged rows'),
              builder: (index, _) {
                final row = rows[index];
                return Builder(builder: (context) {
                  anchors.removeWhere((_, context) => !context.mounted);
                  anchors[row.id] = context;
                  return SizedBox(height: 60, child: Text('${row.id} ${row.text}'));
                });
              },
              signature: (_, row) => row,
              removing: const {},
              anchors: anchors,
              unread: '',
              selecting: false,
            );
          },
        ),
      ),
    ));
    scroll.jumpTo(18000);
    await tester.pump();
    history.settle();
    history.rows[303] = _row(297, text: 'new caption');
    history.refresh();
    await tester.pump();
    final edited = find.text('${_id(297)} new caption');
    expect(edited, findsOneWidget);
    final location = tester.getTopLeft(edited);
    history.rows.insert(0, _row(601));
    history.refresh();
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(edited), location);
    expect(history.peak, lessThanOrEqualTo(6));
  });

  test('ascending media windows honour ties, deletions and a hidden cursor', () {
    final history = _History(310, ascending: true);
    history.rows[29] = _row(30, hidden: true);
    final timeline = history.open();
    expect(timeline.indexOf(_id(31)), 29);
    timeline.watchViewport([_id(60), _id(61)]);
    history.settle();
    history.rows.removeAt(59);
    history.refresh();
    expect(timeline.indexOf(_id(60)), isNull);
    expect(timeline.indexOf(_id(61)), 58);
    expect(timeline.messages.last.id, _id(310));
  });
}
