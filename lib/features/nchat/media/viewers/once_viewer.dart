import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';
import 'package:material_ui/material_ui.dart';

import '../services/view_once.dart';

Future<void> openOnceViewer(
  BuildContext context,
  Conversation room,
  ChatMessage message,
  String uid,
  Stream<void> revoked,
  Map<String, Map<String, String>> profiles,
) async {
  final protection = DeviceProtection.instance;
  final loc = AppLocalizations.of(context);
  final cutoff = room.clearedAt[uid];
  if (protection.sensitiveActive ||
      message.senderId == uid ||
      message.deleted ||
      message.isHiddenFor(uid) ||
      message.isExpired ||
      !isNChatVisual(message) ||
      cutoff != null && message.createdAt?.isAfter(cutoff) != true)
    return;
  final changes = StreamController<void>.broadcast(sync: true);
  var cancelled = false;
  bool active() =>
      !cancelled &&
      context.mounted &&
      uid == downloadOwner(room.id) &&
      !message.isExpired;
  void cancel() {
    if (cancelled) return;
    cancelled = true;
    changes.add(null);
  }

  final access = revoked.listen((_) => cancel());
  final lifecycle = AppLifecycleListener(onHide: cancel);
  final expiry = message.expiresAt;
  final timer = expiry == null
      ? null
      : Timer(expiry.difference(DateTime.now()), cancel);
  final watch = NovaStore.instance
      .doc('chats/${room.id}/messages/${message.id}')
      .snapshots()
      .listen((event) {
        final row = event.data();
        if (row == null && event.fromCache) return;
        if (row == null ||
            row['viewOnce'] != true ||
            row['mediaUrl'] != message.mediaUrl ||
            ChatMessage.fromMap(row, event.id).isHiddenFor(uid) ||
            row['deleted'] == true)
          cancel();
      }, onError: (Object _) => cancel());
  try {
    await protection.sensitive(() async {
      if (!context.mounted || !active()) return;
      var loadingFinished = false;
      final progress = ValueNotifier<double?>(null);
      final navigator = Navigator.of(context, rootNavigator: true);
      final loading = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: Text(loc.ncmViewOnce),
          content: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, value, _) => LinearProgressIndicator(
              value: value,
              semanticsLabel: loc.ncmDownloading,
            ),
          ),
          actions: [TextButton(onPressed: cancel, child: Text(loc.ncCancel))],
        ),
      );
      unawaited(
        navigator.push(loading).then((_) {
          if (!loadingFinished) cancel();
        }),
      );
      final stop = changes.stream.listen((_) {
        if (loading.isActive) navigator.removeRoute(loading);
      });
      try {
        final file = await consumeViewOnce(
          room.id,
          message,
          uid,
          active: active,
          progress: (value) {
            if (active()) progress.value = value;
          },
        );
        if (!context.mounted || !active()) return;
        loadingFinished = true;
        if (loading.isActive) navigator.removeRoute(loading);
        await NChatGalleryViewer.open(
          context,
          items: [
            NChatGalleryItem(
              id: message.id,
              url: message.mediaUrl,
              viewOnceFile: file,
              senderName: attachmentSender(message, profiles),
              senderId: message.senderId,
              senderAvatar: profiles[message.senderId]?['avatar'] ?? '',
              createdAt: message.createdAt?.toLocal(),
              video: message.type == MessageType.video,
            ),
          ],
          initialIndex: 0,
          accessRevoked: changes.stream,
        );
      } finally {
        loadingFinished = true;
        await stop.cancel();
        if (loading.isActive) navigator.removeRoute(loading);
        await loading.completed;
        progress.dispose();
        await disposeViewOnce(room.id, message, uid);
      }
    }, captureMessage: loc.ntNativeCaptureBlocked);
  } on ScreenCaptureActive {
    if (active()) AppNotification.warning(loc.ntNativeCaptureBlocked);
  } on NovaMemberException catch (error) {
    if (active())
      AppNotification.warning(
        error.message == 'media_expired'
            ? loc.ncmExpired
            : loc.ncmDownloadFailed,
      );
  } on Exception {
    if (active()) AppNotification.error(loc.ncmDownloadFailed);
  } finally {
    timer?.cancel();
    lifecycle.dispose();
    await access.cancel();
    await watch.cancel();
    await changes.close();
  }
}
