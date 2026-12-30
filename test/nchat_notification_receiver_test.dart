import 'dart:io';

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart' show InternalUserInfo;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _App extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final apps = await super.initializeCore();
    final user = InternalUserInfo(uid: 'recipient', isAnonymous: false, isEmailVerified: true);
    apps.single.pluginConstants['plugins.flutter.io/firebase_auth'] = {
      'APP_CURRENT_USER': [user.encode(), <Object?>[]],
    };
    return apps;
  }
}

class _Cache extends PathProviderPlatform {
  _Cache(this.directory);
  final Directory directory;
  @override
  Future<String?> getTemporaryPath() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('awesome_notifications');
  final events = <MethodCall>[];
  List<Map> arguments(String method) => [
    for (final call in events)
      if (call.method == method) call.arguments as Map,
  ];
  Future<void> receive(Map<String, String> data, {bool visible = false}) =>
      PushNotificationService.handleBackgroundMessage(RemoteMessage(
        data: data,
        notification: visible ? const RemoteNotification(title: 'Already displayed') : null,
      ));

  setUpAll(() async {
    TestFirebaseCoreHostApi.setUp(_App());
    await Firebase.initializeApp();
    final cache = await Directory.systemTemp.createTemp('nova-receiver-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Cache(cache);
    addTearDown(() async {
      PathProviderPlatform.instance = previous;
      await cache.delete(recursive: true);
    });
  });
  setUp(() {
    events.clear();
    FlutterSecureStorage.setMockInitialValues({
      'nchat.protection.recipient': const LockPolicy(chat: true).encode(),
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      events.add(call);
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Android resync sends the saved topic preference, and a user change surfaces subscription failures', () async {
    const messaging = MethodChannel('plugins.flutter.io/firebase_messaging');
    final service = NewsNotificationService.instance;
    var offline = false;
    messenger.setMockMethodCallHandler(messaging, (call) async {
      if (offline) throw PlatformException(code: 'unavailable');
      events.add(call);
      return <String, dynamic>{};
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(messaging, null);
      currentUserSettings = null;
    });
    currentUserSettings = SettingsModal(notifyNews: true);
    await service.syncSubscription();
    currentUserSettings = SettingsModal(notifyNews: false);
    await service.syncSubscription();
    expect(arguments('Messaging#subscribeToTopic').single['topic'], 'anime_news');
    expect(arguments('Messaging#unsubscribeFromTopic').single['topic'], 'anime_news');
    offline = true;
    await expectLater(service.setSubscription(true), throwsA(isA<FirebaseException>()));
    expect(currentUserSettings!.notifyNews, isFalse);
  });

  test('Android data-only security delivery deduplicates and excludes self, foreign account, and already-visible APNs', () async {
    const alert = {
      'kind': 'security', 'recipientUid': 'recipient', 'locale': 'en',
      'title': 'New NChat sign-in', 'body': 'Review connected devices if this wasn’t you.',
      'updateId': 'login',
    };
    await receive({...alert, 'recipientUid': 'another'});
    await receive({...alert, 'senderId': 'recipient'});
    await receive(alert, visible: true);
    expect(events, isEmpty);
    await Future.wait([receive(alert), receive(alert)]);
    final content = arguments('createNewNotification').single['content'] as Map;
    expect(content['body'], alert['body']);
    expect(content['payload'], {
      'kind': 'security', 'recipientUid': 'recipient', 'locale': 'en', 'updateId': 'login',
    });
  });

  test('protected background message drops actions and preview, sets an actual silent double-vibration channel, and clears badge', () async {
    await receive({
      'kind': 'message', 'recipientUid': 'recipient', 'conversationId': 'dm',
      'senderId': 'friend', 'messageId': 'message-id', 'conversationKind': 'direct',
      'preview': 'true', 'senderName': 'Secret sender', 'body': 'Secret message',
      'senderAvatar': 'https://example.test/Secret', 'locale': 'en',
      'sound': 'false', 'vibrationPattern': 'double', 'badge': '3', 'badgeEnabled': 'false',
    });
    final settings = arguments('setNotificationChannel').single;
    expect(settings['playSound'], isFalse);
    expect(settings['enableVibration'], isTrue);
    expect(settings['vibrationPattern'], [0, 120, 100, 120]);
    expect(settings['channelShowBadge'], isFalse);
    expect(settings['defaultPrivacy'], 'Secret');
    final notice = arguments('createNewNotification').single;
    final content = notice['content'] as Map;
    expect(content['channelKey'], settings['channelKey']);
    expect(content['body'], 'New message');
    expect(content['title'], 'NChat');
    expect(content['payload']['protected'], 'true');
    expect(content['badge'], 0);
    expect(notice.toString(), isNot(contains('Secret')));
    expect(notice['actionButtons'], isNull);
    expect(events.singleWhere((call) => call.method == 'setBadgeCount').arguments, 0);
  });

  test('protected release and incoming call use redacted native content; a foreign or expired call cannot ring', () async {
    await receive({
      'kind': 'contentRelease', 'recipientUid': 'recipient', 'locale': 'en',
      'contentId': 'local:episode', 'updateId': 'episode', 'body': 'New release: Private title',
    });
    final release = arguments('createNewNotification').single['content'] as Map;
    expect(release['body'], 'New episodes and chapters');
    expect(release['payload']['contentId'], 'local:episode');
    events.clear();
    Future<void> ring(String uid, int expires) => NotificationService().pushIncomingCall(
      callId: 'call', callerName: 'Private name', callerAvatar: 'https://example.test/Private',
      video: true,
      payload: {
        'kind': 'call', 'callId': 'call', 'recipientUid': uid, 'locale': 'en',
        'preview': 'false', 'protected': 'true', 'sound': 'false', 'vibration': 'false',
        'expiresAt': '$expires',
      },
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await ring('recipient', now - 500);
    await ring('other', now + 40000);
    expect(events, isEmpty);
    await ring('recipient', now + 40000);
    final native = arguments('createNewNotification').single;
    final channel = arguments('setNotificationChannel').single;
    expect(channel['playSound'], isFalse);
    expect(channel['enableVibration'], isFalse);
    expect(channel['defaultPrivacy'], 'Secret');
    expect(native['content']['body'], 'NChat');
    expect(native['content']['title'], 'Incoming video call');
    expect(native['content']['largeIcon'], isNull);
    expect(native['content']['fullScreenIntent'], isFalse);
    expect((native['actionButtons'] as List).single['key'], 'CALL_DECLINE');
  });
}
