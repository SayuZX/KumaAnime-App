import 'dart:convert';

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/notifications/notification_delivery.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

class NewsNotificationService {
  NewsNotificationService._privateConstructor();

  static final NewsNotificationService _instance = NewsNotificationService._privateConstructor();

  static NewsNotificationService get instance => _instance;

  static const String _topicName = 'anime_news';
  Future<void> _subscription = Future.value();
  static const _storage = FlutterSecureStorage();
  static const _key = 'nova.news.policy';

  // The Android background engine cannot open the main isolate's Hive box.
  // Mirror only the public topic's device opt-in and quiet schedule, never
  // account identifiers, tokens or news text.
  String _policy(bool subscribed) {
    final settings = NChatSettings.instance;
    return jsonEncode({
      'enabled': subscribed && settings.flag('notifications') &&
          !settings.flag('doNotDisturb'),
      if (settings.flag('quietHours')) ...{
        'start': settings.number('quietStart'),
        'end': settings.number('quietEnd'),
      },
    });
  }

  Future<void> syncPolicy({required bool allowed}) async {
    try {
      await _storage.write(key: _key, value: _policy(allowed && currentUserSettings?.notifyNews == true));
    } on Exception catch (error) {
      Logs.app.log('[NEWS_NOTIFICATION] Policy update failed: ${error.runtimeType}');
    }
  }

  Future<bool> consumeBackground(RemoteMessage message) async {
    if (message.from != '/topics/$_topicName') return false;
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    if (message.notification != null || message.data.containsKey('recipientUid')) return true;
    final body = message.data['body'];
    final id = message.data['updateId'] ?? message.messageId;
    if (body is! String || body.trim().isEmpty || id is! String || id.isEmpty) return true;
    final delivery = await NotificationDelivery.open();
    await delivery.activity(_topicName, {'kind': 'news', 'updateId': id}, () async {
      final raw = await _storage.read(key: _key);
      if (raw == null) return;
      final policy = jsonDecode(raw);
      if (policy is! Map || policy['enabled'] != true) return;
      if (policy case {'start': int start, 'end': int end}) {
        final now = DateTime.now();
        if (quietAt(now.hour * 60 + now.minute, start, end)) return;
      }
      if (!await AwesomeNotifications().isNotificationAllowed()) return;
      final posted = await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: int.parse(sha256.convert(utf8.encode('news:$id')).toString().substring(0, 7), radix: 16),
          channelKey: 'kumaanime',
          title: noticeStrings().ntfAnimeNews,
          body: body.trim(),
          category: NotificationCategory.Recommendation,
        ),
      );
      if (!posted) throw PlatformException(code: 'notification_not_posted');
    });
    return true;
  }

  Future<bool> consumeForeground(RemoteMessage message, {required bool allowed}) async {
    if (message.from != '/topics/$_topicName') return false;
    bool enabled() => currentUserSettings?.notifyNews == true &&
        allowActivity(const {'kind': 'news'});
    if (!allowed || message.data.containsKey('recipientUid') || !enabled()) return true;
    final body = message.notification?.body ?? message.data['body'];
    if (body is! String || body.trim().isEmpty) return true;
    final id = message.data['updateId'] ?? message.messageId;
    if (id is! String || id.isEmpty) {
      AppNotification.info(body);
      return true;
    }
    final delivery = await NotificationDelivery.open();
    await delivery.activity(_topicName, {'kind': 'news', 'updateId': id}, () async {
      if (enabled()) AppNotification.info(body);
    });
    return true;
  }

  Future<void> setSubscription(bool enabled, {bool? allowed}) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return Future.value();
    // A startup or token-refresh request must not finish after a later opt-out.
    final operation = _subscription.then((_) async {
      final messaging = FirebaseMessaging.instance;
      final subscribe = enabled && (allowed ?? await AwesomeNotifications().isNotificationAllowed());
      if (subscribe) {
        await messaging.subscribeToTopic(_topicName);
      } else {
        await messaging.unsubscribeFromTopic(_topicName);
      }
      await _storage.write(key: _key, value: _policy(subscribe));
    });
    _subscription = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<void> syncSubscription({bool? allowed}) async {
    try {
      await setSubscription(currentUserSettings?.notifyNews ?? false, allowed: allowed);
    } on Exception catch (error) {
      Logs.app.log('[NEWS_NOTIFICATION] Topic sync failed: ${error.runtimeType}');
    }
  }
}
