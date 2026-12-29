import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';

class NewsNotificationService {
  NewsNotificationService._privateConstructor();

  static final NewsNotificationService _instance = NewsNotificationService._privateConstructor();

  static NewsNotificationService get instance => _instance;

  static const String _topicName = 'anime_news';

  Future<void> syncSubscription() async {
    if (!Platform.isAndroid) return;

    try {
      final enabled = currentUserSettings?.notifyNews ?? false;
      final messaging = FirebaseMessaging.instance;

      if (enabled) {
        await messaging.subscribeToTopic(_topicName);
        Logs.app.log('[NEWS_NOTIFICATION] Subscribed to anime_news topic');
      } else {
        await messaging.unsubscribeFromTopic(_topicName);
        Logs.app.log('[NEWS_NOTIFICATION] Unsubscribed from anime_news topic');
      }
    } catch (e) {
      Logs.app.log('[NEWS_NOTIFICATION] Failed to sync subscription: $e');
    }
  }
}
