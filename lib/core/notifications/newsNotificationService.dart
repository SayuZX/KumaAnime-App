import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';

class NewsNotificationService {
  NewsNotificationService._privateConstructor();

  static final NewsNotificationService _instance = NewsNotificationService._privateConstructor();

  static NewsNotificationService get instance => _instance;

  static const String _topicName = 'anime_news';

  bool consumeForeground(RemoteMessage message, {required bool allowed}) {
    if (message.from != '/topics/$_topicName' ||
        message.data.containsKey('recipientUid')) return false;
    if (allowed && currentUserSettings?.notifyNews == true) {
      final body = message.notification?.body ?? message.data['body'];
      if (body is String && body.trim().isNotEmpty) AppNotification.info(body);
    }
    return true;
  }

  Future<void> setSubscription(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final messaging = FirebaseMessaging.instance;
    if (enabled) {
      await messaging.subscribeToTopic(_topicName);
    } else {
      await messaging.unsubscribeFromTopic(_topicName);
    }
  }

  Future<void> syncSubscription() async {
    try {
      await setSubscription(currentUserSettings?.notifyNews ?? false);
    } on Exception catch (error) {
      Logs.app.log('[NEWS_NOTIFICATION] Topic sync failed: ${error.runtimeType}');
    }
  }
}
