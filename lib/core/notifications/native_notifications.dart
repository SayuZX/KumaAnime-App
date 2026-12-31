import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

AppLocalizations noticeStrings([String? code]) {
  final language =
      code ??
      currentUserSettings?.locale ??
      PlatformDispatcher.instance.locale.languageCode;
  final locale = AppLocalizations.supportedLocales.firstWhere(
    (item) => item.languageCode == language.split(RegExp('[-_]')).first,
    orElse: () => const Locale('en'),
  );
  return lookupAppLocalizations(locale);
}

const moderationNoticeTitle = 'Nova Moderation';

extension ModerationNoticeCopy on AppLocalizations {
  String get moderationPreview => localeName == 'id'
      ? 'Buka Nova untuk melihat pembaruan moderasi.'
      : 'Open Nova to view a moderation update.';
}

const appleNotifications = MethodChannel('app.kumaanime/nchat/notifications');

Future<void> bindAppleNotifications(
  Future<void> Function(String action, Map<String, String> data, String text)
  handle,
) async {
  if (!Platform.isIOS) return;
  appleNotifications.setMethodCallHandler((call) async {
    if (call.method != 'action') return;
    final args = Map<String, String>.from(call.arguments as Map);
    final action = args.remove('action') ?? '';
    final text = args.remove('text') ?? '';
    await handle(action, args, text);
  });
  final loc = noticeStrings();
  await appleNotifications.invokeMethod<void>('configure', {
    'reply': loc.ncNoticeReply,
    'read': loc.ncNoticeRead,
    'send': loc.ncNoticeSend,
    'accept': loc.ncCallAccept,
    'decline': loc.ncCallDecline,
  });
}

String _tone(String? value, bool call) => switch (value) {
  'alarm' => 'alarm',
  'ringtone' => 'ringtone',
  _ => call ? 'ringtone' : 'default',
};

/// Android freezes the behavior of a channel on first use. Create only the
/// finite sound/vibration combinations the user actually selects, never a
/// channel per room, and never delete a device-level override.
Future<String> activityChannel(
  Map<String, String> data, {
  bool call = false,
  bool silent = false,
  bool secret = false,
}) async {
  final sound = !silent && data['sound'] != 'false';
  final vibrate = !silent && data['vibration'] != 'false';
  final badge = !call && data['badgeEnabled'] != 'false';
  final tone = sound ? _tone(data['notificationTone'], call) : 'off';
  final vibration = vibrate
      ? switch (data['vibrationPattern']) {
          'short' => 'short',
          'double' => 'double',
          _ => 'default',
        }
      : 'off';
  final base = call ? 'kumaanime_calls' : 'kumaanime_messages';
  if (call && silent && !secret) return 'kumaanime_calls_silent';
  if (!secret &&
      vibration == 'default' &&
      ((call && tone == 'ringtone') || (!call && tone == 'default' && badge)))
    return base;
  final key =
      '${base}_${tone}_${vibration}_${badge ? 1 : 0}${secret ? '_hidden' : ''}';
  final loc = noticeStrings(data['locale']);
  final label = switch (tone) {
    'alarm' => loc.ncNoticeAlarm,
    'ringtone' => loc.ncNoticeRingtone,
    'off' => loc.ncNoticeQuiet,
    _ => loc.ncNoticeDefault,
  };
  final description = call ? loc.ncNoticeCallsHint : loc.ncNoticeMessagesHint;
  await AwesomeNotifications().setChannel(
    NotificationChannel(
      channelGroupKey: 'kumaanime_group',
      channelKey: key,
      channelName: [
        call ? loc.ncNoticeCalls : loc.ncNoticeMessages,
        label,
        if (vibration == 'short') loc.ncNoticeShort,
        if (vibration == 'double') loc.ncNoticeDouble,
      ].join(' · '),
      channelDescription: description,
      channelShowBadge: badge,
      playSound: sound,
      enableVibration: vibrate,
      vibrationPattern: switch (vibration) {
        'short' => Int64List.fromList([0, 90]),
        'double' => Int64List.fromList([0, 120, 100, 120]),
        _ => null,
      },
      defaultRingtoneType: switch (tone) {
        'ringtone' => DefaultRingtoneType.Ringtone,
        'alarm' => DefaultRingtoneType.Alarm,
        _ => DefaultRingtoneType.Notification,
      },
      importance: call
          ? NotificationImportance.Max
          : NotificationImportance.High,
      defaultPrivacy: secret
          ? NotificationPrivacy.Secret
          : NotificationPrivacy.Private,
    ),
  );
  return key;
}

Map<String, String> actionPayload(Map<String, String> data) {
  final route = switch (data['kind']) {
    'message' => const [
      'conversationId', 'conversationKind', 'messageId', 'createdAt', 'event',
    ],
    'call' || 'call_cancel' => const ['callId', 'calleeUid', 'expiresAt'],
    'roomReminder' => const ['roomId', 'conversationId', 'callType'],
    'missedCall' || 'callReminder' => const ['conversationId', 'conversationKind', 'callType'],
    'spaceBoard' || 'spaceInvite' => const ['conversationId', 'conversationKind'],
    'request' => const ['requestId'],
    'contentRelease' => const ['contentId'],
    _ => const <String>[],
  };
  return {
    for (final key in const ['kind', 'recipientUid', 'updateId', 'protected', 'locale'])
      if (data[key] != null) key: data[key]!,
    for (final key in route)
      if (data[key] != null) key: data[key]!,
  };
}
