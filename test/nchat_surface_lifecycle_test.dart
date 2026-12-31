import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_clock.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_viewport.dart';
import 'package:kumaanime/features/nchat/home/controllers/inbox_presence.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('overlapping rows keep live presence until the last row leaves', (tester) async {
    final events = StreamController<Map<String, Map<String, String>>>.broadcast(sync: true);
    final names = <String>[];
    final presence = InboxPresence((_) => events.stream, (cards) {
      names.add(cards['peer_a']!['nickname']!);
    });
    addTearDown(events.close);
    addTearDown(presence.dispose);
    final oldRow = <DateTime?>[];
    final newRow = <DateTime?>[];
    final deadline = DateTime.utc(2040);
    presence.attach('peer_a', oldRow.add);
    await tester.pump(const Duration(milliseconds: 100));
    events.add({
      'peer_a': {'nickname': 'Rin', 'onlineUntil': deadline.toIso8601String()},
    });
    expect(oldRow, [deadline]);
    expect(presence.attach('peer_a', newRow.add), deadline);
    presence.detach('peer_a', oldRow.add);
    events.add({'peer_a': {'nickname': 'Rina'}});
    expect(oldRow, [deadline]);
    expect(newRow, [null]);
    expect(names, ['Rin', 'Rina']);
    presence.suspend();
    events.add({'peer_a': {'nickname': 'Hidden'}});
    expect(names, ['Rin', 'Rina']);
    presence.resume();
    await tester.pump(const Duration(milliseconds: 100));
    events.add({});
    expect(names.last, 'peer_a');
    presence.detach('peer_a', newRow.add);
    await tester.pump(const Duration(milliseconds: 1));
    expect(events.hasListener, isFalse);
  });

  testWidgets('one message with several links remains live until its final link leaves', (tester) async {
    Set<String> viewport = {};
    Widget page(List<String> links, {bool active = true}) => TickerMode(
      enabled: active,
      child: MediaViewport(
        onChanged: (ids) => viewport = ids.toSet(),
        child: Column(children: [
          for (final link in links)
            MediaViewportItem(key: ValueKey(link), id: link.split('/').first, child: const SizedBox()),
        ]),
      ),
    );
    await tester.pumpWidget(page(['one/a', 'one/b', 'two/a']));
    expect(viewport, {'one', 'two'});
    await tester.pumpWidget(page(['one/b', 'two/a']));
    expect(viewport, {'one', 'two'});
    await tester.pumpWidget(page(['two/a'], active: false));
    expect(viewport, isEmpty);
    await tester.pumpWidget(page(['two/a']));
    expect(viewport, {'two'});
  });

  test('thumbnail decode respects the user cap and reuses near-identical widths', () {
    expect(thumbnailDecodeWidth(112, 4, 160, NChatTier.high), 160);
    final small = thumbnailDecodeWidth(111, 4, 960, NChatTier.lite);
    expect(small, thumbnailDecodeWidth(112, 4, 960, NChatTier.lite));
    expect(small, lessThan(thumbnailDecodeWidth(112, 4, 960, NChatTier.high)));
    expect(thumbnailDecodeWidth(double.infinity, 4, 160, NChatTier.lite), 160);
  });

  testWidgets('a hidden call clock skips ticks and catches up when shown', (tester) async {
    var seconds = 0;
    Widget clock(bool enabled) => Directionality(
      textDirection: TextDirection.ltr,
      child: TickerMode(
        enabled: enabled,
        child: CallClock(builder: (_) => Text('$seconds')),
      ),
    );
    await tester.pumpWidget(clock(true));
    seconds = 1;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1'), findsOneWidget);
    await tester.pumpWidget(clock(false));
    seconds = 30;
    await tester.pump(const Duration(seconds: 29));
    expect(find.text('1'), findsOneWidget);
    await tester.pumpWidget(clock(true));
    expect(find.text('30'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
