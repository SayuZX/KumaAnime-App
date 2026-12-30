import 'dart:async';
import 'dart:io';

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/content/downloads/permission.dart' show downloadKey;

/// Coalesce completions, but never carry a pending summary into a new account.
final class DownloadNotifications {
  DownloadNotifications({required this.member, required this.background});

  final String? Function() member;
  final bool Function() background;
  Timer? _announce;
  int _saved = 0, _failed = 0;

  void cancel() {
    _announce?.cancel();
    _announce = null;
    _saved = _failed = 0;
  }

  void complete({required bool saved}) {
    if (saved) {
      _saved++;
    } else {
      _failed++;
    }
    final uid = member();
    _announce ??= Timer(const Duration(seconds: 2), () => _notify(uid));
  }

  Future<void> _notify(String? uid) async {
    final count = _saved, failures = _failed;
    cancel();
    if (uid != member() || !allowLocalAlert()) return;
    final loc = noticeStrings();
    final message = [
      if (count > 0) loc.offlineSaved(count),
      if (failures > 0) loc.offlineFailed(failures),
    ].join(' · ');
    if (!background()) {
      if (failures > 0) {
        AppNotification.warning(message);
      } else {
        AppNotification.success(message);
      }
      return;
    }
    if (uid == null || !(Platform.isIOS || Platform.isAndroid)) return;
    try {
      final notifier = AwesomeNotifications();
      if (!await notifier.isNotificationAllowed() || member() != uid || !allowLocalAlert()) return;
      await notifier.createNotification(
        content: NotificationContent(
          id: int.parse(downloadKey(['offline', uid]).substring(0, 7), radix: 16),
          channelKey: 'kumaanime_downloads',
          title: loc.offlineLibrary,
          body: message,
          category: NotificationCategory.Progress,
          payload: {'kind': 'contentDownload', 'recipientUid': uid},
        ),
      );
    } on Exception catch (error) {
      Logs.app.log('[DOWNLOADS] Notification unavailable: ${error.runtimeType}');
    }
  }

  bool allowLocalAlert() => currentUserSettings?.notifyDownloadComplete != false &&
      allowActivity(const {'kind': 'contentDownload'});
}
