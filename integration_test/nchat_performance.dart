import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kProfileMode, kReleaseMode;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/stickers/stickers.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

// Isolated AOT run: no Firebase session, production preferences or real rooms.
Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if ((!kProfileMode && !kReleaseMode) || !Platform.isAndroid ||
      (await PackageInfo.fromPlatform()).packageName != 'app.kumaanime.nchatbench') {
    throw StateError('Build with bunnyqa.init.gradle in profile or release');
  }
  currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
  userPreferences = UserPreferencesModal.defaults();
  appTheme = AppColors.dark;
  Hive.init((await getApplicationSupportDirectory()).path);
  final cache = await Hive.openBox('benchmark');
  NChatSettings.instance.attach(cache, null);
  final sticker = StickerRegistry.greetings.first;
  final scroll = ScrollController();
  final surface = ValueNotifier<Widget>(const SizedBox.shrink());
  final times = <ui.FrameTiming>[];
  void collect(List<ui.FrameTiming> values) => times.addAll(values);
  binding.addTimingsCallback(collect);
  runApp(MaterialApp(
    theme: AppTheme.build(appTheme),
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    home: NChatPerformanceScope(child: Scaffold(body: ValueListenableBuilder<Widget>(
      valueListenable: surface, builder: (_, page, _) => NChatPerformanceActivity(child: page),
    ))),
  ));
  await binding.endOfFrame;
  final origin = DateTime.utc(2026, 1, 1);
  ChatMessage message(int id) => ChatMessage(
    id: '$id', senderId: 'member${id % 5}', createdAt: origin.subtract(Duration(seconds: id)),
    type: id % 9 == 0 ? MessageType.sticker : MessageType.text,
    mediaUrl: id % 9 == 0 ? sticker.stickerId : '',
    text: id % 9 == 0 ? '' : 'NChat #$id • ${'Nova ' * (id % 12)}',
    reactions: id % 7 == 0 ? const {'👍': ['member2']} : const {},
  );
  await cache.put('recent', [for (var i = 0; i < 30; i++) {...message(i).toMap(), 'id': '$i'}]);
  final rows = <ChatMessage>[];
  Widget bubble(ChatMessage m) => NChatBubble(
    message: m, mine: m.senderId == 'member1', delivery: NChatDelivery.read,
    reactions: m.reactions, senderName: m.senderId, showSender: true,
  );
  Widget room() => NChatMessageList(
    room: 'bench', owner: 'member1', controller: scroll, messages: rows,
    pending: const [], loading: false, indexOf: int.tryParse,
    pendingBuilder: (item, _, _) => bubble(item.message),
    builder: (i, _) => bubble(rows[i]), signature: (_, m) => m,
    removing: const {}, anchors: {}, unread: '', selecting: false,
  );
  final provider = AssetImage(sticker.animation);
  final context = binding.rootElement!;
  await precacheImage(provider, context);
  print('NCHAT_BENCH ready');
  await Future<void>.delayed(const Duration(seconds: 6));
  final clock = Stopwatch()..start();
  surface.value = Center(child: Image(image: provider, width: 128));
  await binding.endOfFrame;
  final image = clock.elapsedMicroseconds;
  clock.reset();
  rows.addAll((cache.get('recent') as List).cast<Map>().map((map) =>
    ChatMessage.fromMap(Map<String, dynamic>.from(map), map['id'] as String)));
  surface.value = room();
  await binding.endOfFrame;
  final cached = clock.elapsedMicroseconds;
  await Future<void>.delayed(const Duration(seconds: 2));
  final rss = ProcessInfo.currentRss;
  times.clear();
  final task = dev.TimelineTask()..start('NChat.scroll');
  clock.reset();
  for (var pass = 0; pass < 3; pass++) {
    await scroll.animateTo(1350, duration: const Duration(milliseconds: 1250), curve: Curves.linear);
    await scroll.animateTo(0, duration: const Duration(milliseconds: 1250), curve: Curves.linear);
  }
  clock.stop();
  task.finish();
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  binding.removeTimingsCallback(collect);
  if (times.isEmpty) throw StateError('No frame timings');
  int p95(Duration Function(ui.FrameTiming) phase) {
    final values = times.map((t) => phase(t).inMicroseconds).toList()..sort();
    return values[((values.length - 1) * .95).round()];
  }
  final end = times.last.timestampInMicroseconds(ui.FramePhase.rasterFinish);
  final result = {
    'mode': kProfileMode ? 'profile' : 'release', 'chatBuildUs': cached, 'imageBuildUs': image,
    'frames': times.length, 'scrollMs': clock.elapsedMilliseconds,
    'uiP95Us': p95((t) => t.buildDuration), 'rasterP95Us': p95((t) => t.rasterDuration),
    'overBudget': times.where((t) => t.buildDuration.inMicroseconds > 16667 || t.rasterDuration.inMicroseconds > 16667).length,
    'rssStart': rss, 'rssEnd': ProcessInfo.currentRss,
  };
  surface.value = const SizedBox.shrink();
  await binding.endOfFrame;
  final idleFrames = <ui.FrameTiming>[];
  binding.addTimingsCallback(idleFrames.addAll);
  await Future<void>.delayed(const Duration(seconds: 2));
  binding.removeTimingsCallback(idleFrames.addAll);
  result['closedFrames'] = idleFrames.length;
  result['idleAfterDrain'] = idleFrames.where((t) =>
      t.timestampInMicroseconds(ui.FramePhase.vsyncStart) > end + 500000).length;
  print('NCHAT_BENCH ${jsonEncode(result)}');
  scroll.dispose();
  surface.dispose();
  NChatSettings.instance.detach();
  await Hive.close();
}
