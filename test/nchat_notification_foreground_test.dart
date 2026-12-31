import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/download_notifications.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/notifications/notification_delivery.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:material_ui/material_ui.dart';

Future<void> mount(WidgetTester tester) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.build(AppColors.dark),
    builder: (_, child) => AppNotificationHost(child: child!),
    home: const Scaffold(),
  ),
);

void main() {
  late Directory dir;
  late Box settingsBox;
  final settings = NChatSettings.instance;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nchat-alert-');
    settingsBox = await Hive.openBox('settings', path: dir.path);
    settings.attach(settingsBox, null);
    currentUserSettings = SettingsModal(hapticFeedback: false);
  });
  tearDown(() async {
    currentUserSettings = null;
    settings.detach();
    await settingsBox.close();
    await dir.delete(recursive: true);
  });

  testWidgets('login warning is addressed, persistent across retries, and cannot open after account switch', (tester) async {
    await mount(tester);
    const data = {
      'kind': 'security',
      'recipientUid': 'member',
      'updateId': 'login-event',
      'locale': 'en',
      'body': 'Review connected devices if this wasn’t you.',
    };
    String? active;
    final opened = <Map<String, String>>[];
    Future<void> show(Map<String, String> payload) async {
      await tester.runAsync(() => presentForegroundActivity(
        payload,
        activeRecipient: () => active,
        delivery: NotificationDelivery(dir),
        open: (route) async => opened.add(route),
      ));
      await tester.pumpAndSettle();
    }
    await show(data);
    active = 'stranger';
    await show(data);
    active = 'member';
    await show({...data, 'senderId': 'member'});
    expect(find.text(data['body']!), findsNothing);
    await show(data);
    expect(find.text(data['body']!), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened, [
      {'kind': 'security', 'recipientUid': 'member', 'updateId': 'login-event', 'locale': 'en'},
    ]);
    await show(data);
    expect(find.text(data['body']!), findsNothing);
    await show({...data, 'updateId': 'another-login'});
    active = 'stranger';
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
  });

  testWidgets('standing changes reach only the owner once, without carrying private moderation data', (tester) async {
    await mount(tester);
    const payload = {
      'kind': 'standing', 'recipientUid': 'member', 'updateId': 'decision',
      'locale': 'en', 'body': 'Private moderation reason',
      'reason': 'Private moderation reason', 'violationId': 'private-case',
      'status': 'at_risk', 'operation': 'timeout',
    };
    final opened = <Map<String, String>>[];
    Future<void> deliver(String recipient) async {
      await tester.runAsync(() => presentForegroundActivity(
        payload,
        activeRecipient: () => recipient,
        delivery: NotificationDelivery(dir),
        open: (route) async => opened.add(route),
      ));
      await tester.pumpAndSettle();
    }
    await deliver('other');
    expect(find.textContaining('Nova Moderation'), findsNothing);
    await deliver('member');
    expect(find.textContaining('Nova Moderation'), findsOneWidget);
    expect(find.textContaining('Private moderation reason'), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened.single, {
      'kind': 'standing', 'recipientUid': 'member', 'updateId': 'decision',
      'locale': 'en',
    });
    await deliver('member');
    expect(find.textContaining('Nova Moderation'), findsNothing);
  });

  testWidgets('release rechecks DND and local privacy; opening keeps the content route, not the private title', (tester) async {
    await mount(tester);
    const data = {
      'kind': 'contentRelease',
      'recipientUid': 'member',
      'updateId': 'release-one',
      'contentId': 'local:episode',
      'locale': 'en',
      'body': 'New release: Private title',
      'preview': 'true',
    };
    Map<String, String>? opened;
    Future<void> deliver() async {
      await tester.runAsync(() => presentForegroundActivity(
        data,
        activeRecipient: () => 'member',
        delivery: NotificationDelivery(dir),
        open: (route) async { opened = route; },
      ));
      await tester.pumpAndSettle();
    }
    await tester.runAsync(() => settings.update({'doNotDisturb': true}));
    await deliver();
    expect(find.text('Open'), findsNothing);
    await tester.runAsync(() => settings.update({'doNotDisturb': false, 'contentReleaseNotifications': false}));
    await deliver();
    expect(find.text('Open'), findsNothing);
    await tester.runAsync(() => settings.update({'contentReleaseNotifications': true, 'hidePreview': true}));
    await deliver();
    expect(find.textContaining('Private title'), findsNothing);
    expect(find.text('New episodes and chapters'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(opened?['contentId'], 'local:episode');
    expect(opened?.containsKey('body'), isFalse);
  });

  testWidgets('download summaries reset when owners change, resume after cancellation and recheck quiet settings', (tester) async {
    await mount(tester);
    var member = 'first';
    final notices = DownloadNotifications(member: () => member, background: () => false);
    addTearDown(notices.cancel);
    Future<void> flush() async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }
    notices.complete(saved: true);
    member = 'second';
    await flush();
    expect(find.textContaining('ready offline'), findsNothing);
    notices.complete(saved: true);
    currentUserSettings = SettingsModal(notifyDownloadComplete: false);
    await flush();
    expect(find.textContaining('ready offline'), findsNothing);
    currentUserSettings = SettingsModal(locale: 'en', notifyDownloadComplete: true, hapticFeedback: false);
    notices.complete(saved: true);
    await tester.runAsync(() => settings.update({'doNotDisturb': true}));
    await flush();
    expect(find.textContaining('ready offline'), findsNothing);
    await tester.runAsync(() => settings.update({'doNotDisturb': false, 'mentionsOnly': true}));
    notices.complete(saved: false);
    notices.cancel();
    notices.complete(saved: true);
    notices.complete(saved: true);
    notices.complete(saved: false);
    await flush();
    expect(find.text('2 items ready offline · 1 download failed'), findsOneWidget);
    AppNotification.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('a new owner starts a fresh summary and enabling later cannot replay suppressed downloads', (tester) async {
    await mount(tester);
    currentUserSettings = SettingsModal(locale: 'en', hapticFeedback: false);
    var member = 'old';
    final notices = DownloadNotifications(member: () => member, background: () => false);
    addTearDown(notices.cancel);
    notices.complete(saved: false);
    member = 'new';
    await tester.runAsync(() => settings.update({'doNotDisturb': true}));
    notices.complete(saved: false);
    await tester.runAsync(() => settings.update({'doNotDisturb': false}));
    notices.complete(saved: true);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.textContaining('ready offline'), findsOneWidget);
    expect(find.textContaining('failed'), findsNothing);
    AppNotification.dismiss();
    await tester.pumpAndSettle();
  });

  testWidgets('public topic only shows opted-in device news, never addressed data or permission-denied events', (tester) async {
    await mount(tester);
    final news = NewsNotificationService.instance;
    const message = RemoteMessage(
      from: '/topics/anime_news',
      notification: RemoteNotification(body: 'New article'),
    );
    await news.consumeForeground(message, allowed: true);
    currentUserSettings = SettingsModal(notifyNews: true, hapticFeedback: false);
    await news.consumeForeground(message, allowed: false);
    await news.consumeForeground(const RemoteMessage(
      from: '/topics/anime_news',
      data: {'recipientUid': 'someone', 'body': 'Private'},
    ), allowed: true);
    await tester.pumpAndSettle();
    expect(find.text('Private'), findsNothing);
    expect(find.text('New article'), findsNothing);
    await tester.runAsync(() => settings.update({'doNotDisturb': true}));
    await news.consumeForeground(message, allowed: true);
    await tester.pumpAndSettle();
    expect(find.text('New article'), findsNothing);
    await tester.runAsync(() => settings.update({'doNotDisturb': false, 'mentionsOnly': true}));
    await news.consumeForeground(message, allowed: true);
    await tester.pumpAndSettle();
    expect(find.text('New article'), findsOneWidget);
    AppNotification.dismiss();
    await tester.pumpAndSettle();
  });

  test('a room mute suppresses its calls but not releases; call previews never restore redacted fields', () async {
    await settings.update({'hidePreview': true, 'inAppSounds': false});
    await settings.update({'muteUntil': -1, 'chatPreview': true, 'hidePreview': false, 'vibration': false}, room: 'dm');
    expect(allowIncomingCall('dm', true), isFalse);
    expect(allowActivity({'kind': 'contentRelease'}), isTrue);
    final call = foregroundPolicy({
      'kind': 'call', 'chatId': 'dm', 'preview': 'false', 'callerName': 'Private',
      'callerAvatar': 'https://example.test/photo', 'body': 'Private', 'badgeEnabled': 'false',
    }, 'member');
    expect(call['callerName'], isEmpty);
    expect(call['body'], isEmpty);
    expect(call['callerAvatar'], isEmpty);
    expect(call['badgeEnabled'], 'false');
    expect(call['sound'], 'false');
    expect(call['vibration'], 'false');
  });
}
