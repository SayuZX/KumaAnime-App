import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../controllers/settings.dart';

Future<void> showNChatMute(
  BuildContext context,
  String conversationId, {
  bool notify = true,
}) async {
  final chat = ChatService.instance;
  final l = AppLocalizations.of(context);
  final owner = chat.uid;
  if (owner == null) return;
  final store = NChatSettings.instance;
  if (store.owner != owner) {
    AppNotification.error(l.ahSignInAgain);
    return;
  }
  final enable = !store.isMuted(conversationId);
  int? minutes;
  if (enable) {
    final choices = {
      15: l.nsMuteMinutes(15),
      60: l.nsMuteHour,
      480: l.ncMute8h,
      1440: l.ncMute1d,
      10080: l.ncMute1w,
      0: l.nsCustomDuration,
      -1: l.ncMuteAlways,
    };
    minutes = await AppBottomSheet.show<int>(
      context,
      title: l.ncMuteFor,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in choices.entries)
              NChatSettingsRow(
                icon: item.key < 0
                    ? AppIcons.notificationOff01
                    : AppIcons.clock01,
                label: item.value,
                onTap: () => Navigator.pop(sheet, item.key),
              ),
          ],
        ),
      ),
    );
    if (minutes == null || !context.mounted) return;
    if (minutes == 0) {
      final raw = await AppDialog.input(
        context,
        title: l.nsCustomDuration,
        hint: l.nsMinuteInput,
        confirmLabel: l.ncMute,
      );
      if (raw == null) return;
      minutes = int.tryParse(raw.trim());
      if (minutes == null ||
          minutes < 1 ||
          minutes > Duration.minutesPerDay * 365) {
        AppNotification.warning(l.nsInvalidDuration);
        return;
      }
    }
  }
  if (!context.mounted || owner != chat.uid || owner != store.owner) return;
  if (enable == store.isMuted(conversationId)) {
    AppNotification.warning(l.nciChanged);
    return;
  }
  try {
    final duration = minutes != null && minutes > 0
        ? Duration(minutes: minutes)
        : null;
    await chat.setMuted(conversationId, enable, duration: duration);
    if (notify &&
        owner == chat.uid &&
        owner == store.owner &&
        store.isMuted(conversationId) == enable) {
      if (store.syncing) {
        AppNotification.info(l.nsOfflinePending);
        return;
      }
      final expiry = store.number('muteUntil', room: conversationId);
      final until = expiry <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiry);
      AppNotification.success(
        !enable
            ? l.ncUnmute
            : until == null
            ? l.ncMuteAlways
            : l.nsMuteUntil(until, until),
      );
    }
  } on FirebaseException catch (error) {
    if (owner != chat.uid || owner != store.owner) return;
    AppNotification.error(novaErrorText(l, store.syncError ?? error, fallback: l.nchatAccountSaveFailed));
  }
}
