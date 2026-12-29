import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';

class NewsNotificationService {
  NewsNotificationService._privateConstructor();

  static final NewsNotificationService _instance = NewsNotificationService._privateConstructor();

  static NewsNotificationService get instance => _instance;

  static const String _topicName = 'anime_news';

  Future<void> setSubscription(bool enabled) async {
    if (!Platform.isAndroid) return;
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
