import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart' show currentUserSettings;
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/notifications/notification_actions.dart';
import 'package:kumaanime/core/notifications/notification_delivery.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';

class NotificationService {
  Future<void> init({bool requestPermission = false}) async {
    final accent = AppTokens.accent;
    final loc = noticeStrings();
    await AwesomeNotifications().initialize(
      'resource://drawable/ic_launcher_foreground',
      [
        NotificationChannel(
          channelGroupKey: 'kumaanime_group',
          channelKey: 'kumaanime',
          channelName: loc.ncNoticeGeneral,
          channelDescription: loc.ncNoticeGeneralHint,
          defaultColor: accent,
          playSound: false,
          ledColor: Colors.white,
          importance: NotificationImportance.Default,
          defaultPrivacy: NotificationPrivacy.Private,
        ),
        NotificationChannel(
          channelGroupKey: 'kumaanime_group',
          channelKey: 'kumaanime_messages',
          channelName: loc.ncNoticeMessages,
          channelDescription: loc.ncNoticeMessagesHint,
          channelShowBadge: true,
          defaultColor: accent,
          playSound: true,
          enableVibration: true,
          ledColor: Colors.white,
          importance: NotificationImportance.High,
          defaultPrivacy: NotificationPrivacy.Private,
        ),
        NotificationChannel(
          channelGroupKey: 'kumaanime_group',
          channelKey: 'kumaanime_downloads',
          channelName: loc.dlTitle,
          channelDescription: loc.ncNoticeDownloadHint,
          defaultColor: accent,
          playSound: false,
          enableVibration: false,
          ledColor: Colors.white,
          importance: NotificationImportance.Low,
          defaultPrivacy: NotificationPrivacy.Private,
        ),
        NotificationChannel(
          channelGroupKey: 'kumaanime_group',
          channelKey: 'kumaanime_calls',
          channelName: loc.ncNoticeCalls,
          channelDescription: loc.ncNoticeCallsHint,
          channelShowBadge: false,
          defaultColor: accent,
          playSound: true,
          enableVibration: true,
          locked: true,
          defaultRingtoneType: DefaultRingtoneType.Ringtone,
          ledColor: Colors.white,
          importance: NotificationImportance.Max,
          defaultPrivacy: NotificationPrivacy.Private,
        ),
        NotificationChannel(
          channelGroupKey: 'kumaanime_group',
          channelKey: 'kumaanime_calls_silent',
          channelName: '${loc.ncNoticeCalls} · ${loc.ncNoticeQuiet}',
          channelDescription: loc.ncNoticeCallsHint,
          channelShowBadge: false,
          defaultColor: accent,
          playSound: false,
          enableVibration: false,
          locked: true,
          ledColor: Colors.white,
          importance: NotificationImportance.Max,
          defaultPrivacy: NotificationPrivacy.Private,
        ),
      ],
      debug: false,
      channelGroups: [
        NotificationChannelGroup(
          channelGroupKey: 'kumaanime_group',
          channelGroupName: 'Nova',
        ),
      ],
    );
    if (requestPermission && Platform.isIOS) {
      await NotificationController.bindAppleActions();
    }
    if (requestPermission) {
      final allowed = await AwesomeNotifications().isNotificationAllowed();
      if (!allowed) {
        await AwesomeNotifications().requestPermissionToSendNotifications();
      }
    }
  }

  Future<void> pushBasicNotification(
    int id,
    String title,
    String content,
  ) async {
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id,
        channelKey: "kumaanime",
        title: title,
        body: content,
        color: AppTokens.accent,
        notificationLayout: NotificationLayout.BigText,
        wakeUpScreen: false,
        category: NotificationCategory.Recommendation,
      ),
    );
  }

  int _stableNotificationId(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    final id = hash & 0x7fffffff;
    return id == 0 ? 1 : id;
  }

  int messageNotificationId(String conversationId) =>
      _stableNotificationId('message:$conversationId');

  Future<void> pushMessageNotification({
    required String conversationId,
    required String title,
    required String content,
    required Map<String, String> payload,
    String avatar = '',
  }) async {
    final loc = noticeStrings(payload['locale']);
    final group = !const {
      'direct',
      'support',
    }.contains(payload['conversationKind']);
    final hidden = payload['protected'] == 'true' || payload['preview'] != 'true';
    if (hidden) {
      title = 'NChat';
      content = loc.ncNoticeNew;
      avatar = '';
    }
    final clean = actionPayload(payload);
    if (Platform.isIOS) {
      await appleNotifications.invokeMethod<void>('message', {
        ...clean,
        'body': content,
        'title': title,
        'chatName': hidden ? '' : payload['chatName'] ?? '',
        if (!hidden && payload['senderId'] != null) 'senderId': payload['senderId']!,
        'senderAvatar': avatar,
        'sound': payload['sound'] ?? 'true',
        'preview': '${!hidden}',
      });
      return;
    }
    final posted = await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: messageNotificationId(conversationId),
        channelKey: await activityChannel(payload, secret: hidden),
        groupKey:
            'message_${payload['recipientUid']}_${conversationId}_$hidden',
        title: title,
        body: content,
        summary: group && !hidden ? payload['chatName'] : null,
        largeIcon: avatar.startsWith('https://') ? avatar : null,
        roundedLargeIcon: true,
        color: AppTokens.accent,
        notificationLayout: group
            ? NotificationLayout.MessagingGroup
            : NotificationLayout.Messaging,
        category: NotificationCategory.Message,
        payload: clean,
        badge: payload['badgeEnabled'] == 'false'
            ? 0
            : int.tryParse(payload['badge'] ?? ''),
      ),
      actionButtons: payload['protected'] == 'true'
          ? null
          : [
              NotificationActionButton(
                key: 'NCHAT_REPLY',
                label: loc.ncNoticeReply,
                requireInputText: true,
                isAuthenticationRequired: true,
                actionType: ActionType.SilentBackgroundAction,
              ),
              NotificationActionButton(
                key: 'NCHAT_READ',
                label: loc.ncNoticeRead,
                isAuthenticationRequired: true,
                actionType: ActionType.SilentBackgroundAction,
              ),
            ],
    );
    if (!posted) throw PlatformException(code: 'notification_not_posted');
  }

  Future<void> clearReadMessages(String room, String uid, int through) async {
    final delivery = await NotificationDelivery.open();
    await delivery.receive(uid, room, '', through, () async {
      if (uid == FirebaseAuth.instance.currentUser?.uid) {
        await cancelMessages(room, uid: uid, through: through);
      }
    }, clear: true);
  }

  Future<void> cancelMessages(String room, {String? uid, int? through}) async {
    if (Platform.isIOS) {
      await appleNotifications.invokeMethod<void>('clear', {
        'conversationId': room,
        'recipientUid': ?uid,
        'through': ?through,
      });
    }
    await AwesomeNotifications().cancel(messageNotificationId(room));
  }

  Future<void> pushActivity(Map<String, String> data) async {
    final kind = data['kind'];
    final hidden = kind == 'standing' ||
        data['protected'] == 'true' || data['preview'] == 'false';
    final channel = await activityChannel(data, secret: hidden);
    if (data['recipientUid'] != FirebaseAuth.instance.currentUser?.uid) return;
    final loc = noticeStrings(data['locale']);
    final posted = await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: _stableNotificationId(
          '${data['recipientUid']}:$kind:${data['updateId']}',
        ),
        channelKey: channel,
        title: !hidden ? data['title'] : switch (kind) {
          'standing' => moderationNoticeTitle,
          'contentRelease' => 'Nova',
          _ => 'NChat',
        },
        body: !hidden ? data['body'] : switch (kind) {
          'standing' => loc.moderationPreview,
          'contentRelease' => loc.nvReleaseAlerts,
          'quest' => loc.ncNoticeQuest,
          'request' => loc.ncNoticeRequest,
          _ => data['body'],
        },
        badge: data['badgeEnabled'] == 'false' ? 0 : null,
        payload: actionPayload(data),
        category: NotificationCategory.Social,
      ),
    );
    if (!posted) throw PlatformException(code: 'notification_not_posted');
  }

  removeNotification(int id) {
    AwesomeNotifications().cancel(id);
  }

  Future<void> updateNotificationProgressBar({
    required int id,
    required int currentStep,
    required int maxStep,
    required String fileName,
    required String path,
  }) async {
    int progress = ((currentStep / maxStep) * 100).round();
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id,
        channelKey: 'kumaanime_downloads',
        groupKey: 'kumaanime_downloads',
        title: fileName,
        body: '${noticeStrings().ncNoticeDownloading} · $progress%',
        summary: 'Nova',
        category: NotificationCategory.Progress,
        payload: {'path': path, 'id': id.toString()},
        notificationLayout: NotificationLayout.ProgressBar,
        progress: progress.toDouble(),
        locked: true,
        autoDismissible: false,
        color: AppTokens.accent,
      ),
      actionButtons: [
        NotificationActionButton(
          key: "cancel",
          label: noticeStrings().dlCancel,
          actionType: ActionType.SilentAction,
          isDangerousOption: true,
        ),
      ],
    );
  }

  Future<void> downloadCompletionNotification({
    required int id,
    required String fileName,
    required String path,
  }) async {
    if (currentUserSettings?.notifyDownloadComplete == false ||
        !allowActivity(const {'kind': 'contentDownload'}) ||
        !await AwesomeNotifications().isNotificationAllowed()) {
      await AwesomeNotifications().cancel(id);
      return;
    }
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id,
        channelKey: 'kumaanime_downloads',
        groupKey: 'kumaanime_downloads',
        title: noticeStrings().ncNoticeDownloaded,
        body: fileName,
        summary: 'Nova',
        category: NotificationCategory.Progress,
        notificationLayout: NotificationLayout.BigText,
        payload: {'path': path, 'id': id.toString()},
        locked: false,
        autoDismissible: true,
        color: AppTokens.accent,
      ),
      actionButtons: [
        NotificationActionButton(
          key: "open_file",
          label: noticeStrings().ncNoticePlay,
          actionType: ActionType.SilentAction,
        ),
      ],
    );
  }

  Future<void> pushIncomingCall({
    required String callId,
    required String callerName,
    required String callerAvatar,
    required bool video,
    required Map<String, String> payload,
    bool silent = false,
  }) async {
    final uid = payload['recipientUid'] ?? payload['calleeUid'] ?? '';
    if (uid.isEmpty || FirebaseAuth.instance.currentUser?.uid != uid) return;
    if (Platform.isIOS &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    final loc = noticeStrings(payload['locale']);
    final id = _stableNotificationId('call:$callId');
    final show = payload['preview'] == 'true' && payload['protected'] != 'true';
    final avatarUrl =
        show &&
            payload['callerAvatar'] != '' &&
            callerAvatar.startsWith('https://')
        ? callerAvatar
        : null;
    final expires = int.tryParse(payload['expiresAt'] ?? '');
    if (expires != null && expires <= DateTime.now().millisecondsSinceEpoch) return;
    final channel = await activityChannel(
      payload,
      call: true,
      silent: silent,
      secret: !show,
    );
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    final remaining = expires == null
        ? 45000
        : expires - DateTime.now().millisecondsSinceEpoch;
    if (remaining < 1000) return;
    final accent = AppTokens.accent;
    // A full-screen intent opens the actual caller page, not its redacted
    // notification. Respect preview opt-outs even on unlocked profiles.
    final fullScreen = show &&
        (!silent || Platform.isAndroid &&
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed);
    final posted = await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: id,
        channelKey: channel,
        timeoutAfter: Duration(milliseconds: remaining),
        title: video ? loc.ncCallIncomingVideo : loc.ncCallIncomingVoice,
        body: show && callerName.isNotEmpty ? callerName : 'NChat',
        largeIcon: avatarUrl,
        category: NotificationCategory.Call,
        fullScreenIntent: fullScreen,
        wakeUpScreen: fullScreen,
        locked: true,
        autoDismissible: false,
        color: accent,
        payload: {...actionPayload(payload), 'recipientUid': uid},
      ),
      actionButtons: [
        if (payload['protected'] != 'true')
          NotificationActionButton(
            key: "CALL_ACCEPT",
            isAuthenticationRequired: true,
            label: loc.ncCallAccept,
            actionType: ActionType.Default,
          ),
        NotificationActionButton(
          key: "CALL_DECLINE",
          label: loc.ncCallDecline,
          actionType: ActionType.SilentBackgroundAction,
          isDangerousOption: true,
        ),
      ],
    );
    if (!posted) throw PlatformException(code: 'notification_not_posted');
  }

  Future<void> cancelIncomingCall(String callId) async {
    if (Platform.isIOS) {
      await appleNotifications.invokeMethod<void>('clear', {'callId': callId});
    }
    await AwesomeNotifications().cancel(_stableNotificationId('call:$callId'));
  }
}

class NotificationController {
  static Future<void> bindAppleActions() =>
      bindAppleNotifications(handleAction);
  static Future<void> Function(Map<String, String>)? _onOpenPayload;
  static Map<String, String>? _pendingOpenPayload;

  static Future<void> setOpenHandler(
    Future<void> Function(Map<String, String>) handler,
  ) async {
    _onOpenPayload = handler;
    final pending = _pendingOpenPayload;
    _pendingOpenPayload = null;
    if (pending != null) await handler(pending);
  }

  static void clearOpenHandler() {
    _onOpenPayload = null;
  }

  static Future<void> consumeInitialAction() async {
    try {
      final action = await AwesomeNotifications()
          .getInitialNotificationAction(removeFromActionEvents: true)
          .timeout(const Duration(seconds: 4));
      if (action != null) await onActionReceivedMethod(action);
    } on Exception catch (error) {
      Logs.messages.log(
        'Initial notification unavailable: ${error.runtimeType}',
      );
    }
  }

  @pragma("vm:entry-point")
  static Future<void> onActionReceivedMethod(
    ReceivedAction receivedAction,
  ) async {
    final payload = receivedAction.payload ?? const {};
    if (receivedAction.buttonKeyPressed == 'cancel') {
      final id = int.tryParse(payload['id'] ?? '');
      if (id == null) return;
      NotificationService().removeNotification(id);
      DownloadManager().cancelDownload(id);
      return;
    }
    if (receivedAction.buttonKeyPressed == 'open_file') {
      final path = payload['path'] ?? '';
      if (path.isEmpty) return;
      OpenFile.open(path, type: "video/mp4");
      return;
    }
    await handleAction(
      receivedAction.buttonKeyPressed,
      payload.map((key, value) => MapEntry(key, value ?? '')),
      receivedAction.buttonKeyInput,
    );
  }

  static Future<void> handleAction(
    String button,
    Map<String, String> data,
    String text,
  ) async {
    if (data['kind'] == null || !await FirebaseBootstrap.ensureInitialized())
      return;
    final uid = data['recipientUid'] ?? data['calleeUid'];
    if (uid == null || FirebaseAuth.instance.currentUser?.uid != uid) return;
    if ((button == 'CALL_DECLINE' || button == 'CALL_ACCEPT') &&
        data['kind'] != 'call') return;
    if (button == 'CALL_DECLINE') {
      await CallService.declineFromNotification(data);
      return;
    }
    if (button == 'NCHAT_READ' || button == 'NCHAT_REPLY') {
      try {
        final done = await performMessageAction(
          data,
          reply: button == 'NCHAT_REPLY' ? text : null,
        );
        final through = int.tryParse(data['createdAt'] ?? '');
        if (done &&
            through != null &&
            uid == FirebaseAuth.instance.currentUser?.uid) {
          await NotificationService().clearReadMessages(
            data['conversationId']!,
            uid,
            through,
          );
        }
      } on Exception catch (error) {
        Logs.messages.log('Notification action failed: ${error.runtimeType}');
        if (uid != FirebaseAuth.instance.currentUser?.uid) return;
        await NotificationService().pushActivity({
          ...data,
          'title': 'NChat',
          'body': noticeStrings(data['locale']).ncNoticeActionFailed,
          'updateId': data['messageId'] ?? '',
          'sound': 'false',
        });
      }
      return;
    }
    if (button.isNotEmpty && button != 'CALL_ACCEPT') return;
    final accept = button == 'CALL_ACCEPT' && data['protected'] != 'true' &&
        !await DeviceProtection.isProtected(uid);
    final clean = {...actionPayload(data), if (accept) 'action': 'accept'};
    final handler = _onOpenPayload;
    if (handler == null) {
      _pendingOpenPayload = clean;
    } else {
      await handler(clean);
    }
  }
}
