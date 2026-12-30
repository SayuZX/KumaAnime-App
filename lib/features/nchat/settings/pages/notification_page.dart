import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/features/nchat/calls/widgets/full_screen_call_setting.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../controllers/settings.dart';
import '../widgets/preference.dart';

import 'package:permission_handler/permission_handler.dart';

import '../widgets/mute.dart';

class NChatNotificationSettings extends StatelessWidget {
  const NChatNotificationSettings({super.key, this.room});
  final String? room;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final alerts = {
      'directNotifications': l.nsDirectNotifications,
      'groupNotifications': l.nsGroupNotifications,
      'communityNotifications': l.nsCommunityNotifications,
      'clanNotifications': l.nsClanNotifications,
      'requestNotifications': l.nsRequestNotifications,
      'friendNotifications': l.nsFriendNotifications,
      'contentReleaseNotifications': l.nvReleaseAlerts,
    };
    final replies = {
      'notifyMentions': l.nsNotifyMentions,
      'notifyReplies': l.nsNotifyReplies,
      'notifyReactions': l.nsNotifyReactions,
      'mentionsOnly': l.nsMentionsOnly,
    };
    final calls = {
      'callNotifications': l.nsCallNotifications,
      'voiceCallNotifications': l.nsVoiceCallNotifications,
      'videoCallNotifications': l.nsVideoCallNotifications,
    };
    final preview = {
      'chatPreview': room == null ? l.nsPreviewDefault : l.nsChatPreview,
      'hidePreview': l.nsHidePreview,
    };
    final store = NChatSettings.instance;
    return SettingsPanel(
      title: l.nchatAccountNotifications,
      room: room,
      keys: [
        'notifications',
        'badge',
        'inAppSounds',
        ...alerts.keys,
        ...replies.keys,
        ...calls.keys,
        ...preview.keys,
        'messagePreview',
        'sound',
        'vibration',
        'notificationTone',
        'vibrationPattern',
        'doNotDisturb',
        'quietHours',
        'quietStart',
        'quietEnd',
        'timezoneOffset',
        'muteUntil',
      ],
      children: [
        NChatSettingsSection(
          label: l.ncNoticeGeneral,
          children: [
            Preference('notifications', l.nsNotifications, room: room),
            if (room case final id?)
              ValueListenableBuilder<int>(
                valueListenable: store.changes('muteUntil'),
                builder: (context, _, _) {
                  final enabled = store.isMuted(id);
                  final until = store.number('muteUntil', room: id);
                  final time = DateTime.fromMillisecondsSinceEpoch(until);
                  return NChatSettingsRow(
                    label: enabled ? l.ncUnmute : l.ncMute,
                    icon: enabled
                        ? AppIcons.notificationOff01
                        : AppIcons.notification03,
                    value: !enabled
                        ? null
                        : until < 0
                        ? l.ncMuteAlways
                        : l.nsMuteUntil(time, time),
                    onTap: () => showNChatMute(context, id),
                  );
                },
              ),
            if (room == null) Preference('badge', l.nsBadge),
            if (room == null)
              NChatSettingsRow(
                label: l.nsDeviceNotifications,
                icon: AppIcons.settings01,
                onTap: () async {
                  final push = PushNotificationService.instance;
                  try {
                    final status = await Permission.notification.status;
                    if (!context.mounted) return;
                    if (status.isDenied && push.available) {
                      if (!await NChatPermissionSheet.notifications(context) ||
                          !context.mounted)
                        return;
                      if (!await push.enableNotifications() &&
                          context.mounted) {
                        AppNotification.info(
                          l.setupPermissionDenied,
                          actionLabel: l.stateOpenSettings,
                          onAction: openAppSettings,
                        );
                      }
                      return;
                    }
                    if (!await openAppSettings()) {
                      AppNotification.warning(l.setupPermissionDenied);
                    }
                  } on Exception catch (error) {
                    if (context.mounted) {
                      AppNotification.error(novaErrorText(l, error, fallback: l.setupPermissionDenied));
                    }
                  }
                },
              ),
          ],
        ),
        if (room == null)
          NChatSettingsSection(
            label: l.nsCategories,
            children: switches(alerts),
          ),
        NChatSettingsSection(
          label: l.ncNoticeMessages,
          children: switches(replies, room: room),
        ),
        NChatSettingsSection(
          label: l.ncNoticeCalls,
          children: [
            ...switches(calls, room: room),
            if (room == null && Platform.isAndroid) const FullScreenCallSetting(),
          ],
        ),
        NChatSettingsSection(
          label: l.ncmAudio,
          footer: l.nsChannelHint,
          children: [
            Preference('sound', l.nsSound, room: room),
            if (room == null) Preference('inAppSounds', l.nsInAppSounds),
            Preference(
              'notificationTone',
              l.nsNotificationTone,
              room: room,
              options: {
                'default': l.nsUseDefault,
                'ringtone': l.nsRingtone,
                'alarm': l.nsAlarm,
              },
            ),
            Preference('vibration', l.nsVibration, room: room),
            Preference(
              'vibrationPattern',
              l.nsVibrationPattern,
              room: room,
              options: {
                'default': l.nsUseDefault,
                'short': l.nsShort,
                'double': l.nsDouble,
              },
            ),
          ],
        ),
        NChatSettingsSection(
          label: l.nchatAccountPrivacy,
          footer: room == null ? l.nsPreviewExplanation : null,
          children: [
            if (room == null) Preference('messagePreview', l.nsPreviewLimit),
            ...switches(preview, room: room),
          ],
        ),
        ValueListenableBuilder<int>(
          valueListenable: store.changes('quietHours'),
          builder: (context, _, _) => NChatSettingsSection(
            label: l.tabJadwal,
            children: [
              if (room == null) Preference('doNotDisturb', l.nsDoNotDisturb),
              Preference('quietHours', l.nsQuietHours, room: room),
              if (store.flag('quietHours', room: room))
                for (final e in {
                  'quietStart': l.nsQuietStart,
                  'quietEnd': l.nsQuietEnd,
                }.entries)
                  ValueListenableBuilder<int>(
                    valueListenable: store.changes(e.key),
                    builder: (context, _, _) {
                      final minutes = store.number(e.key, room: room);
                      final time = TimeOfDay(
                        hour: minutes ~/ 60,
                        minute: minutes % 60,
                      );
                      return NChatSettingsRow(
                        label: e.value,
                        value: time.format(context),
                        onTap: () async {
                          final owner = store.owner;
                          final value = await showTimePicker(
                            context: context,
                            initialTime: time,
                          );
                          if (value != null &&
                              context.mounted &&
                              owner == store.owner) {
                            await applySettings(context, {
                              e.key: value.hour * 60 + value.minute,
                            }, room: room);
                          }
                        },
                      );
                    },
                  ),
            ],
          ),
        ),
      ],
    );
  }
}
