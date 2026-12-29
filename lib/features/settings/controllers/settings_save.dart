import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';

/// Publish theme, playback and cache side effects only after the Hive write.
Future<bool> saveSettings(
  SettingsModal changes, {
  List<String> reset = const [],
  int? themeId,
}) async {
  try {
    await Settings().writeSettings(changes, reset: reset, themeId: themeId);
    return true;
  } on HiveError catch (error) {
    settingsSaveFailed(error);
  } on IOException catch (error) {
    settingsSaveFailed(error);
  }
  return false;
}

void settingsSaveFailed(Object error) {
  final loc = noticeStrings();
  AppNotification.error(novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed));
}
