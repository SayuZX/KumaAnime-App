import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/file_open.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/forward/forward.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart'
    show canForwardMessage;
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart' show mediaExtension;
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';

bool get canSaveNChatMedia =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

Future<bool> saveNChatMedia(String roomId, ChatMessage message) async {
  final uid = downloadOwner(roomId);
  if (!canSaveNChatMedia ||
      uid == null ||
      message.deleted ||
      message.isHiddenFor(uid) ||
      !isNChatVisual(message) ||
      safeMediaUri(message.mediaUrl) == null)
    return false;
  try {
    if (!await DeviceMediaService.instance.ensurePermission()) return false;
    if (uid != downloadOwner(roomId)) return false;
    final file = await NChatDownloads.instance.task(roomId, message).start();
    if (file == null ||
        uid != downloadOwner(roomId) ||
        message.isHiddenFor(uid))
      return false;
    final title = file.uri.pathSegments.last;
    if (message.type == MessageType.video) {
      await PhotoManager.editor.saveVideo(file, title: title);
    } else {
      await PhotoManager.editor.saveImageWithPath(file.path, title: title);
    }
    DeviceMediaService.instance.invalidate();
    return true;
  } on Exception {
    return false;
  }
}

Future<bool> saveMediaBatch(
  BuildContext context,
  String roomId,
  Iterable<ChatMessage> messages,
) async {
  final l = AppLocalizations.of(context);
  final uid = downloadOwner(roomId);
  if (!canSaveNChatMedia || uid == null || messages.isEmpty) return false;
  final media = DeviceMediaService.instance;
  final allowed = await media.ensurePermission(force: true);
  if (!context.mounted || uid != downloadOwner(roomId)) return false;
  if (!allowed) {
    final settings = await AppDialog.confirm(
      context,
      title: l.statePermissionTitle,
      body: context.spaceText(
        'Allow photo access to save these items to your gallery.',
        'Izinkan akses foto untuk menyimpan media ini ke galeri.',
      ),
      confirmLabel: l.stateOpenSettings,
    );
    if (settings && context.mounted && uid == downloadOwner(roomId)) {
      try {
        await media.openSettings();
      } on PlatformException {
        AppNotification.error(l.ncActionFailed);
      } on MissingPluginException {
        AppNotification.error(l.ncActionFailed);
      }
    }
    return false;
  }
  var saved = 0;
  final close = AppNotification.loading(l.ncGallerySave);
  try {
    for (final message in messages) {
      if (!context.mounted || downloadOwner(roomId) != uid) return false;
      if (!await saveNChatMedia(roomId, message)) break;
      saved++;
    }
  } finally {
    close();
  }
  if (!context.mounted || uid != downloadOwner(roomId)) return false;
  if (saved != messages.length) {
    AppNotification.error(l.ncmSaveFailed(saved, messages.length));
    return false;
  }
  AppNotification.success(l.ncmSaved(saved));
  return true;
}

String mediaStamp(BuildContext context, ChatMessage message, String sender) {
  final time = message.createdAt;
  return [
    if (sender.isNotEmpty) sender,
    if (time != null)
      DateFormat.yMMMd(AppLocalizations.of(context).localeName)
          .add_Hm()
          .format(time.toLocal()),
  ].join(' · ');
}

Future<void> jumpToMedia(
  BuildContext context,
  Conversation room,
  String id,
  ValueChanged<String>? onJump,
) async {
  if (onJump != null) {
    onJump(id);
    return;
  }
  final chat = ChatService.instance;
  final uid = chat.uid;
  if (uid == null) return;
  final kind = nchatKindFrom(room.kind);
  final peer = kind == NChatKind.direct
      ? await chat.peerInfo(room.otherParticipant(uid))
      : {'uid': room.id, 'nickname': room.name, 'avatar': room.avatar};
  if (!context.mounted || chat.uid != uid) return;
  await NChatRoutes.push<void>(
    context,
    AndroidChatRoomPage(
      conversationId: room.id,
      kind: kind,
      peerInfo: peer,
      initialMessageId: id,
    ),
  );
}

Future<bool> deleteNChatMedia(
  BuildContext context,
  Conversation room,
  ChatMessage message,
) async {
  final chat = ChatService.instance;
  final uid = chat.uid;
  if (uid == null) return false;
  final l = AppLocalizations.of(context);
  final everyone = uid == message.senderId || room.permits(uid, 'moderate');
  final result = await AppDialog.confirmWithOption(
    context,
    title: l.ncDeleteMessage,
    body: l.ncDeleteMessagePrompt,
    confirmLabel: l.ncDelete,
    cancelLabel: l.ncCancel,
    optionLabel: everyone ? l.ncDeleteAlsoForEveryone : null,
    danger: true,
  );
  if (!result.confirmed || uid != chat.uid) return false;
  try {
    if (everyone && result.option) {
      await chat.deleteMessagesForEveryone(room.id, [message.id]);
    } else {
      await chat.hideMessagesForMe(room.id, [message.id]);
    }
    return true;
  } on Exception catch (error) {
    if (context.mounted && chat.uid == uid) AppNotification.error(novaErrorText(l, error, fallback: l.nsMediaChangeFailed));
    return false;
  }
}

Future<void> openDownloaded(BuildContext context, NChatDownload task) async {
  final l = AppLocalizations.of(context);
  bool allowed() => context.mounted && task.uid == downloadOwner(task.room) &&
      !task.message.deleted && !task.message.isHiddenFor(task.uid);
  if (!allowed()) return;
  if (task.expired) return requestMediaResend(context, task);
  try {
    final file = await task.start();
    if (!allowed() || task.paused) return;
    if (file == null) {
      if (task.expired) {
        AppNotification.warning(l.ncmExpired);
      } else if (task.failed) {
        AppNotification.error(l.ncmDownloadFailed);
      }
      return;
    }
    final content = await inspectAttachment(file, mediaExtension(task.message));
    if (!context.mounted || !allowed() || task.file?.path != file.path) return;
    if (content == null) {
      AppNotification.warning(l.ncmUnsafeFile);
      return;
    }
    if (content.preview case final text?) {
      final open = await AppBottomSheet.show<bool>(
        context,
        title: mediaName(task.message),
        titleTrailing: Builder(builder: (sheet) => AppIconButton(
          icon: AppIcons.arrowUpRight01,
          tooltip: l.ncOpen,
          onPressed: () => Navigator.pop(sheet, true),
        )),
        child: SelectableText(text),
      );
      if (open != true || !allowed() || task.file?.path != file.path) return;
    }
    final result = await OpenFile.open(file.path, type: content.mime, isIOSAppOpen: true);
    if (result.type != ResultType.done) AppNotification.error(l.ncmOpenFailed);
  } on Exception {
    AppNotification.error(l.ncmOpenFailed);
  }
}

Future<void> shareNChatAttachment(
  BuildContext context, {
  String? link,
  NChatDownload? task,
}) async {
  final l = AppLocalizations.of(context);
  String? owner() =>
      task == null ? ChatService.instance.uid : downloadOwner(task.room);
  final uid = owner();
  if (uid == null || task != null && task.uid != uid) return;
  try {
    final file = await task?.start();
    if (!context.mounted ||
        uid != owner() ||
        task?.message.isHiddenFor(uid) == true)
      return;
    if (file == null && link == null) {
      if (task?.failed == true) AppNotification.error(l.ncmDownloadFailed);
      return;
    }
    final box = context.findRenderObject();
    final size = MediaQuery.sizeOf(context);
    final fileName = task == null ? '' : nchatFileNameOf(task.message).trim();
    final safeName = fileName.replaceAll(
      RegExp(r'[\\/:*?"<>|\x00-\x1f\u202a-\u202e\u2066-\u2069]'),
      '_',
    );
    await SharePlus.instance.share(
      ShareParams(
        text: link,
        files: file == null ? null : [XFile(file.path)],
        fileNameOverrides:
            file != null &&
                safeName.isNotEmpty &&
                safeName != '.' &&
                safeName != '..'
            ? [safeName]
            : null,
        sharePositionOrigin: box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : Offset.zero & size,
      ),
    );
  } on Exception {
    AppNotification.error(l.ncShareFailed);
  }
}

Future<void> clearNChatDownload(
  BuildContext context,
  NChatDownload task,
) async {
  final l = AppLocalizations.of(context);
  if (task.original) return;
  if (!await AppDialog.confirm(
    context,
    title: l.ncmClear,
    body: l.ncmClearHint,
    confirmLabel: l.ncmClear,
    danger: true,
  ))
    return;
  try {
    await task.clear();
  } on Exception catch (error) {
    AppNotification.error(novaErrorText(l, error, fallback: l.nsMediaChangeFailed));
  }
}

void mediaInformation(
  BuildContext context,
  ChatMessage message,
  String sender,
) {
  final l = AppLocalizations.of(context);
  final bytes = nchatFileSizeOf(message);
  final width = message.extras['width'];
  final height = message.extras['height'];
  final duration = nchatDurationOf(message);
  AppBottomSheet.show<void>(
    context,
    title: l.ncmInfo,
    child: SelectableText(
      [
        mediaStamp(context, message, sender),
        if (mediaName(message).isNotEmpty) mediaName(message),
        if (message.extras['mime'] case final String mime) mime,
        if (message.extras['mediaQuality'] == 'hd') l.ncmHd,
        if (message.extras['mediaQuality'] == 'original') l.ncmOriginal,
        if (width != null && height != null) '$width × $height',
        if (duration > 0) nchatElapsedLabel(duration * 1000),
        if (bytes > 0) nchatFileSizeLabel(bytes),
        if (message.text.trim().isNotEmpty) message.text.trim(),
      ].join('\n'),
      style: context.appColors.typography.body,
    ),
  );
}

List<NChatMenuEntry> attachmentActions(
  BuildContext context,
  Conversation room,
  SpaceAttachment item, {
  required bool link,
  required VoidCallback jump,
  VoidCallback? select,
  VoidCallback? open,
  String sender = '',
}) {
  final l = AppLocalizations.of(context);
  final task = link
      ? null
      : NChatDownloads.instance.task(room.id, item.message);
  final target = item.uri.toString();
  final shareable = link && safeMediaUri(target, link: true) != null;
  final owner = ChatService.instance.uid;
  return [
    if (select != null)
      NChatMenuEntry(
        icon: AppIcons.checkmarkCircle01,
        label: l.ncSelect,
        onTap: select,
      ),
    if (open != null)
      NChatMenuEntry(
        icon: AppIcons.arrowUpRight01,
        label: l.ncOpen,
        onTap: open,
      ),
    if (shareable)
      NChatMenuEntry(
        icon: AppIcons.copy01,
        label: l.ncCopyLinkAction,
        onTap: () async {
          if (owner == null ||
              owner != ChatService.instance.uid ||
              item.message.isHiddenFor(owner))
            return;
          try {
            await Clipboard.setData(ClipboardData(text: target));
            AppNotification.success(l.ncLinkCopied);
          } on PlatformException {
            AppNotification.error(l.novaClipboardFailed);
          }
        },
      ),
    if (task != null || shareable)
      NChatMenuEntry(
        icon: AppIcons.share01,
        label: link ? l.ncShareLinkAction : l.ncShareSend,
        onTap: () {
          if (owner == null ||
              owner != ChatService.instance.uid ||
              item.message.isHiddenFor(owner))
            return;
          shareNChatAttachment(context, link: link ? target : null, task: task);
        },
      ),
    if (canForwardMessage(item.message, ChatService.instance.uid ?? ''))
      NChatMenuEntry(
        icon: AppIcons.arrowRight02,
        label: l.ncForward,
        onTap: () => showNChatForward(
          context,
          conversationId: room.id,
          messages: [item.message],
        ),
      ),
    NChatMenuEntry(icon: AppIcons.message01, label: l.ncmJump, onTap: jump),
    if (task != null) ...[
      NChatMenuEntry(
        icon: AppIcons.informationCircle,
        label: l.ncmInfo,
        onTap: () => mediaInformation(context, item.message, sender),
      ),
      if (task.running || task.paused)
        NChatMenuEntry(
          icon: AppIcons.cancelCircle,
          label: l.ncCancel,
          onTap: task.cancel,
        ),
      if (task.expired && task.uid != task.message.senderId)
        NChatMenuEntry(
          icon: AppIcons.repeat,
          label: l.ncmRequestResend,
          onTap: () => requestMediaResend(context, task),
        ),
      if (task.file != null && !task.original)
        NChatMenuEntry(
          icon: AppIcons.delete02,
          label: l.ncmClear,
          destructive: true,
          onTap: () => clearNChatDownload(context, task),
        ),
    ],
  ];
}
