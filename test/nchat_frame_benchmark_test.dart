import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('group burst keeps rows lazy while scrolling 10,020 messages', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 740);
    addTearDown(tester.view.reset);
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
    final box = await Hive.openBox('frame_prefs', bytes: Uint8List(0));
    NChatSettings.instance.attach(box, null);
    addTearDown(() async {
      NChatSettings.instance.detach();
      await box.close();
    });
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final newest = ValueNotifier(10019);
    addTearDown(newest.dispose);
    final time = DateTime.utc(2026);
    final rows = List.generate(10140, (id) => ChatMessage(
      id: '$id', senderId: 'member${id % 5}', text: 'NChat #$id ${'Nova ' * (id % 10)}',
      createdAt: time.add(Duration(seconds: id)),
    )).reversed.toList(growable: false);
    var built = 0;
    Widget bubble(ChatMessage row) {
      built++;
      return NChatBubble(message: row, mine: false, delivery: NChatDelivery.sent);
    }
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.build(appTheme), locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      home: Scaffold(body: ValueListenableBuilder<int>(
        valueListenable: newest,
        builder: (context, last, _) {
          final visible = rows.sublist(10139 - last);
          return NChatMessageList(
            room: 'group', owner: 'me', controller: scroll,
            messages: visible, pending: const [], loading: false,
            indexOf: (id) => last - int.parse(id),
            pendingBuilder: (item, _, _) => bubble(item.message),
            builder: (i, _) => bubble(visible[i]), signature: (_, m) => m,
            removing: const {}, anchors: {}, unread: '', selecting: false,
          );
        },
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('NChat #10019'), findsOneWidget);
    final initial = built;
    final rss = ProcessInfo.currentRss;
    final durations = <int>[];
    for (var frame = 0; frame < 60; frame++) {
      newest.value += 2;
      scroll.jumpTo((frame % 15) * 24);
      final clock = Stopwatch()..start();
      await tester.pump(const Duration(milliseconds: 17));
      durations.add(clock.elapsedMicroseconds);
    }
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.textContaining('NChat #10139'), findsOneWidget);
    expect(built, lessThan(1000), reason: 'must not build the entire timeline');
    durations.sort();
    print('NCHAT_HOST initial=$initial built=$built pumpP50Us=${durations[29]} '
        'pumpP95Us=${durations[56]} rssStart=$rss rssEnd=${ProcessInfo.currentRss}');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(scroll.hasClients, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
