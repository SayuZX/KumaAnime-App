import 'dart:async';
import 'dart:io';

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart' show InternalUserInfo;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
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
  var allowed = true;
  var posted = true;
  var badgeUnavailable = false;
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
    allowed = posted = true;
    badgeUnavailable = false;
    FlutterSecureStorage.setMockInitialValues({
      'nchat.protection.recipient': const LockPolicy(chat: true).encode(),
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      events.add(call);
      if (call.method == 'isNotificationAllowed') return allowed;
      if (call.method == 'createNewNotification') return posted;
      if (call.method == 'setBadgeCount' && badgeUnavailable) {
        throw PlatformException(code: 'unsupported_badge');
      }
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

  test('topic resync removes permission-denied devices and serializes a racing opt-out', () async {
    const messaging = MethodChannel('plugins.flutter.io/firebase_messaging');
    final service = NewsNotificationService.instance;
    final subscribing = Completer<void>();
    final release = Completer<void>();
    final steps = <String>[];
    messenger.setMockMethodCallHandler(messaging, (call) async {
      if (call.method == 'Messaging#subscribeToTopic') {
        subscribing.complete();
        await release.future;
        steps.add('on');
      } else if (call.method == 'Messaging#unsubscribeFromTopic') {
        steps.add('off');
      }
      return <String, dynamic>{};
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(messaging, null);
      currentUserSettings = null;
    });
    currentUserSettings = SettingsModal(notifyNews: true);
    await service.syncSubscription(allowed: false);
    expect(steps, ['off']);
    final start = service.syncSubscription(allowed: true);
    await subscribing.future;
    final stop = service.setSubscription(false);
    await Future<void>.delayed(Duration.zero);
    release.complete();
    await Future.wait([start, stop]);
    expect(steps, ['off', 'on', 'off']);
  });

  test('background data-only news honors device opt-in, permission, DND, topic scope and event identity', () async {
    const messaging = MethodChannel('plugins.flutter.io/firebase_messaging');
    messenger.setMockMethodCallHandler(messaging, (_) async => <String, dynamic>{});
    final dir = await Directory.systemTemp.createTemp('nova-news-policy-');
    final box = await Hive.openBox('news', path: dir.path);
    final settings = NChatSettings.instance;
    settings.attach(box, null);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(messaging, null);
      currentUserSettings = null;
      settings.detach();
      await box.close();
      await dir.delete(recursive: true);
    });
    Future<void> news(String id, {bool visible = false, String? recipient}) =>
        PushNotificationService.handleBackgroundMessage(RemoteMessage(
          from: '/topics/anime_news', messageId: id,
          notification: visible ? const RemoteNotification(body: 'Already visible') : null,
          data: {'body': 'New article', if (recipient != null) 'recipientUid': recipient,
            'kind': 'security', 'updateId': id},
        ));
    await news('not-subscribed');
    await PushNotificationService.handleBackgroundMessage(const RemoteMessage(
      from: '/topics/unrelated',
      data: {'kind': 'security', 'recipientUid': 'recipient', 'updateId': 'wrong-topic', 'body': 'Foreign'},
    ));
    currentUserSettings = SettingsModal(notifyNews: true);
    final service = NewsNotificationService.instance;
    await service.syncSubscription(allowed: true);
    currentUserSettings = null;
    await news('already-visible', visible: true);
    await news('addressed', recipient: 'recipient');
    allowed = false;
    await news('denied');
    allowed = true;
    currentUserSettings = SettingsModal(notifyNews: true);
    await settings.update({'quietHours': true, 'quietStart': 0, 'quietEnd': 0});
    await service.syncPolicy(allowed: true);
    await news('quiet');
    await settings.update({'quietHours': false, 'doNotDisturb': true});
    await service.syncPolicy(allowed: true);
    await news('dnd');
    expect(arguments('createNewNotification'), isEmpty);
    await settings.update({'doNotDisturb': false});
    await service.syncPolicy(allowed: true);
    currentUserSettings = null;
    await Future.wait([news('once'), news('once')]);
    await service.setSubscription(false);
    await news('disabled');
    final notice = arguments('createNewNotification').single['content'] as Map;
    expect(notice['channelKey'], 'kumaanime');
    expect(notice['body'], 'New article');
    expect(notice['payload'], isNull);
  });

  test('permission denial does not consume login alerts or block silent cancellation', () async {
    const alert = {
      'kind': 'security', 'recipientUid': 'recipient', 'updateId': 'pending-permission',
      'body': 'Review login', 'title': 'New sign-in', 'conversationId': 'not-a-chat',
      'senderAvatar': 'https://example.test/Private', 'callId': 'not-a-call',
      'sound': 'false', 'vibration': 'false', 'badgeEnabled': 'false',
    };
    allowed = false;
    await receive(alert);
    await receive({'kind': 'call_cancel', 'recipientUid': 'recipient', 'callId': 'stopped'});
    expect(arguments('createNewNotification'), isEmpty);
    expect(events.any((call) => call.method == 'cancelNotification'), isTrue);
    allowed = true;
    posted = false;
    await expectLater(receive(alert), throwsA(isA<PlatformException>()));
    events.clear();
    posted = true;
    await receive(alert);
    await receive(alert);
    final notice = arguments('createNewNotification').single['content'] as Map;
    expect(notice['payload'], {
      'kind': 'security', 'recipientUid': 'recipient', 'updateId': 'pending-permission',
    });
    expect(notice['badge'], 0);
    final channel = arguments('setNotificationChannel').single;
    expect(channel['playSound'], isFalse);
    expect(channel['enableVibration'], isFalse);
    expect(channel['channelShowBadge'], isFalse);
  });

  test('a badge failure cannot replay a successfully posted alert; server protection survives an unlocked device', () async {
    FlutterSecureStorage.setMockInitialValues({});
    badgeUnavailable = true;
    const data = {
      'kind': 'message', 'recipientUid': 'recipient', 'conversationId': 'badge',
      'messageId': 'once', 'preview': 'true', 'protected': 'true', 'locale': 'en',
      'body': 'Private text', 'senderId': 'Private sender', 'chatName': 'Private room',
      'senderAvatar': 'https://example.test/Private', 'badge': '5',
    };
    await receive(data);
    await receive(data);
    final create = arguments('createNewNotification').single;
    expect(create.toString(), isNot(contains('Private')));
    expect(create['content']['body'], 'New message');
    expect(create['actionButtons'], isNull);
    expect(events.where((call) => call.method == 'setBadgeCount'), hasLength(1));
  });

  test('privacy locks added in transit hide release titles and scheduled room names', () async {
    for (final kind in ['contentRelease', 'roomReminder', 'request', 'quest']) {
      await receive({
        'kind': kind, 'recipientUid': 'recipient', 'locale': 'en', 'updateId': 'protected-$kind',
        'preview': 'true', 'title': 'Private name', 'body': kind == 'roomReminder' ? 'Starting now' : 'Private title',
        'callerUid': 'Private caller', 'senderId': 'Private sender', 'roomId': 'room', 'contentId': 'local:show',
      });
    }
    final results = arguments('createNewNotification');
    expect(results, hasLength(4));
    expect(results.toString(), isNot(contains('Private')));
    expect(results.first['content']['payload']['contentId'], 'local:show');
    expect(results.first['content']['payload']['roomId'], isNull);
    expect(results[1]['content']['payload']['roomId'], 'room');
    expect(results[1]['content']['payload']['contentId'], isNull);
    expect(arguments('setNotificationChannel').every((data) => data['defaultPrivacy'] == 'Secret'), isTrue);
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

  test('an incoming call with hidden previews cannot launch the caller page over the lock screen', () async {
    await NotificationService().pushIncomingCall(
      callId: 'hidden-preview', callerName: 'Private name', callerAvatar: 'https://example.test/private',
      video: true,
      payload: {
        'kind': 'call', 'callId': 'hidden-preview', 'recipientUid': 'recipient', 'locale': 'en',
        'preview': 'false', 'protected': 'false', 'sound': 'true', 'vibration': 'true',
      },
    );
    final native = arguments('createNewNotification').single;
    expect(native['content']['body'], 'NChat');
    expect(native['content']['largeIcon'], isNull);
    expect(native['content']['fullScreenIntent'], isFalse);
    expect(native['content']['wakeUpScreen'], isFalse);
    final actions = (native['actionButtons'] as List).cast<Map>();
    expect(actions.map((action) => action['key']), ['CALL_ACCEPT', 'CALL_DECLINE']);
    expect(actions.first['isAuthenticationRequired'], isTrue);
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
