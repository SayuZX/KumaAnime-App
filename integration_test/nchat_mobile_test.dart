import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_preview.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart'
    show HubRow;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import 'content_licensed.dart';

final _displayed = StreamController<ReceivedNotification>.broadcast();

@pragma('vm:entry-point')
Future<void> _onDisplayed(ReceivedNotification notification) async {
  _displayed.add(notification);
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  licensedMediaTests();
  late Directory directory;
  late Box box;
  final settings = NChatSettings.instance;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('nchat-integration-');
    box = await Hive.openBox(HiveBox.kumaanime.boxName, path: directory.path);
    settings.attach(box, null);
  });
  tearDownAll(() async {
    settings.detach();
    await box.close();
    await directory.delete(recursive: true);
  });
  Widget app(
    Widget screen, {
    required AppColors palette,
    String language = 'id',
  }) {
    appTheme = palette;
    currentUserSettings = SettingsModal(
      darkMode: palette.isDark,
      locale: language,
    );
    return MaterialApp(
      theme: AppTheme.build(palette),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => NovaEventScope(child: child!),
      home: screen,
    );
  }

  testWidgets('localized settings, keyboard search, toggles and restart', (
    tester,
  ) async {
    final loc = lookupAppLocalizations(const Locale('id'));
    await tester.pumpWidget(
      app(const AndroidNChatSettingsPage(), palette: AppColors.dark),
    );
    await tester.pumpAndSettle();
    expect(find.text(loc.ncSettings), findsOneWidget);
    await tester.tap(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, loc.nsSendOnEnter);
    await tester.pumpAndSettle();
    final result = find.byWidgetPredicate(
      (w) => w is HubRow && w.title == loc.nsSendOnEnter,
    );
    expect(result, findsOneWidget);
    await tester.ensureVisible(result);
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.byType(NChatBehaviorPage), findsOneWidget);
    final before = settings.flag('sendOnEnter');
    await tester.tap(find.text(loc.nsSendOnEnter).last);
    await tester.pumpAndSettle();
    expect(settings.flag('sendOnEnter'), !before);
    await box.flush();
    await tester.pumpWidget(const SizedBox.shrink());
    settings.detach();
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName, path: directory.path);
    settings.attach(box, null);
    expect(settings.flag('sendOnEnter'), !before);
  });
  testWidgets('room appearance changes do not leak between conversations', (
    tester,
  ) async {
    for (final palette in [AppColors.light, AppColors.dark, AppColors.amoled]) {
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: NChatAppearancePreview(room: 'first', expanded: true),
          ),
          palette: palette,
          language: 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NChatBubble), findsWidgets);
      expect(
        await settings.update({
          'wallpaper': 'waves',
          'fontSize': 18,
          'bubbleRadius': 18,
        }, room: 'first'),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(settings.number('fontSize', room: 'second'), 0);
      expect(settings.number('fontSize', room: 'first'), 18);
    }
  });
  testWidgets(
    'rapid scroll across native settings, supported frame timing counters',
    (tester) async {
      await tester.pumpWidget(
        app(const NChatNotificationSettings(), palette: AppColors.dark),
      );
      await tester.pumpAndSettle();
      final frames = <FrameTiming>[];
      final collect = frames.addAll;
      binding.addTimingsCallback(collect);
      try {
        for (final dy in [-450.0, -380.0, -280.0, 420.0, 380.0, 560.0]) {
          await tester.timedDrag(
            find.byType(SingleChildScrollView).first,
            Offset(0, dy),
            const Duration(milliseconds: 240),
          );
          await tester.pumpAndSettle();
        }
      } finally {
        binding.removeTimingsCallback(collect);
      }
      expect(frames, isNotEmpty);
      final timings = FrameTimingSummarizer(frames).summary;
      binding.reportData = {'performance': timings};
      debugPrint('NCHAT_PERFORMANCE ${jsonEncode(timings)}');
      expect(
        find
            .text(lookupAppLocalizations(const Locale('id')).nsNotifications)
            .hitTestable(),
        findsOneWidget,
      );
    },
  );
  testWidgets('notification posts once per room and clears after reading', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const NChatNotificationSettings(), palette: AppColors.light),
    );
    final service = NotificationService();
    await service.init(requestPermission: false);
    if (!await Permission.notification.isGranted)
      fail('Grant notification permission before running the device suite');
    final notifications = AwesomeNotifications();
    await notifications.setListeners(
      onActionReceivedMethod: NotificationController.onActionReceivedMethod,
      onNotificationDisplayedMethod: _onDisplayed,
    );
    const room = 'integration-local';
    final id = service.messageNotificationId(room);
    Future<void> expectVisible(bool expected) async {
      // NotificationManager posts and cancels asynchronously after the method
      // channel returns. Observe the status bar, not a fixed frame delay.
      final elapsed = Stopwatch()..start();
      while (true) {
        final active = await notifications
            .getAllActiveNotificationIdsOnStatusBar();
        if (active.contains(id) == expected ||
            elapsed.elapsed >= const Duration(seconds: 8)) {
          expect(
            active,
            expected ? equals([id]) : isEmpty,
            reason: 'Status bar after ${elapsed.elapsedMilliseconds} ms',
          );
          return;
        }
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final message in ['m1', 'm2']) {
      final displayed = _displayed.stream.firstWhere(
        (notice) => notice.id == id && notice.payload?['messageId'] == message,
      );
      await service.pushMessageNotification(
        conversationId: room,
        title: 'NChat',
        content: message,
        payload: {
          'conversationId': room,
          'kind': 'message',
          'messageId': message,
          'recipientUid': 'local',
          'preview': 'true',
          'conversationKind': 'direct',
          'sound': 'false',
          'vibration': 'false',
        },
      );
      await displayed.timeout(const Duration(seconds: 60));
      await expectVisible(true);
    }
    await service.cancelMessages(room);
    await expectVisible(false);
  });
  testWidgets('native microphone capture, pause, resume and discard', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const NChatVoiceVideoPage(), palette: AppColors.dark),
    );
    if (!await Permission.microphone.isGranted)
      fail('Grant microphone permission before running the device suite');
    final mic = VoiceNoteRecorder(
      onInterrupted: (take) => fail('unexpected interruption'),
      onPause: () {
        expect(find.byType(NChatVoiceVideoPage), findsOneWidget);
      },
    );
    expect(await mic.start(), VoiceRecordStart.started);
    await tester.pump(const Duration(milliseconds: 700));
    expect(await mic.setPaused(true), isTrue);
    await tester.pump(const Duration(milliseconds: 120));
    expect(await mic.setPaused(false), isTrue);
    await tester.pump(const Duration(milliseconds: 700));
    final take = await mic.stop();
    expect(take, isNotNull);
    final file = File(take!.path);
    expect(await file.length(), greaterThan(0));
    await take.discard();
    expect(await file.exists(), isFalse);
  });
}
