import 'package:collection/collection.dart' show mergeSort;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/features/nchat/home/services/saved_messages.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatForwardSheet.dart'
    show NChatForwardSheet;
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';

import 'forward_batch.dart';
import 'forward_directory.dart';
import 'forward_models.dart';
import 'forward_progress.dart';

Future<bool> showNChatForward(
  BuildContext context, {
  required String conversationId,
  required List<ChatMessage> messages,
}) async {
  final chat = ChatService.instance;
  final owner = chat.uid;
  final loc = AppLocalizations.of(context);
  if (owner == null ||
      conversationId.isEmpty ||
      messages.isEmpty ||
      messages.any((message) => !canForwardMessage(message, owner))) {
    AppNotification.error(loc.nfwdRestricted);
    return false;
  }
  final ordered = {for (final message in messages) message.id: message}.values
      .toList(growable: false);
  if (ordered.length > 1) {
    mergeSort(
      ordered,
      compare: (a, b) => (a.createdAt?.microsecondsSinceEpoch ?? 0).compareTo(
        b.createdAt?.microsecondsSinceEpoch ?? 0,
      ),
    );
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  late ForwardDirectory directory;
  final result = await navigator.push<NChatForwardResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ForwardPicker(
        owner: owner,
        sourceId: conversationId,
        messages: ordered,
        onLoaded: (value) => directory = value,
      ),
    ),
  );
  if (result == null ||
      !navigator.mounted ||
      !context.mounted ||
      chat.uid != owner)
    return false;
  final targets = {
    for (final target in directory.targets) target.conversationId: target,
  };
  final batchId = chat.newForwardBatchId();
  final opened = <String>{};
  final batch = ForwardBatch(
    targets: [for (final id in result.conversationIds) targets[id]!],
    messages: ordered,
    caption: result.caption,
    deliver: (target, message, caption) async {
      if (chat.uid != owner) throw ChatAccessDenied(target.conversationId);
      if (target.newDirect && !opened.contains(target.conversationId)) {
        final room = await chat.openConversationWith(target.peerUid);
        if (room.id != target.conversationId || !room.canPost(owner))
          throw ChatAccessDenied(room.id);
        opened.add(room.id);
      }
      if (mediaIdOf(message.mediaUrl) != null) {
        final task = NChatDownloads.instance.task(conversationId, message);
        final source = await task.start();
        if (source == null || chat.uid != owner || task.uid != owner ||
            !canForwardMessage(message, owner)) {
          throw ChatAccessDenied(conversationId);
        }
        final item = PendingText(
          sender: owner,
          text: result.hideCaption ? '' : message.text,
          type: message.type,
          reply: null,
          replyName: '',
          original: true,
          localPath: source.path,
          extras: {
            'fileName': nchatFileNameOf(message),
            for (final key in ['width', 'height', 'duration', 'fileSize'])
              if (message.extras[key] != null) key: message.extras[key],
            'mediaForward': {
              'conversationId': conversationId,
              'messageId': message.id,
              'batchId': batchId,
              'hideSender': result.hideSender,
              'hideCaption': result.hideCaption,
              'caption': caption,
            },
          },
        );
        if (!await RoomDelivery.instance.enqueue(target.conversationId, item)) {
          throw const FormatException('media_outbox');
        }
        return;
      }
      await chat.forwardMessage(
        target.conversationId,
        message,
        owner: owner,
        sourceConversationId: conversationId,
        batchId: batchId,
        hideSender: result.hideSender,
        hideCaption: result.hideCaption,
        caption: caption,
      );
    },
  );
  final sent = await navigator.push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ForwardProgress(batch: batch),
    ),
  );
  if (sent == true && context.mounted && chat.uid == owner) {
    AppNotification.success(
      AppLocalizations.of(context).nfwdSent(result.conversationIds.length),
    );
  }
  return sent == true;
}

class _ForwardPicker extends StatefulWidget {
  const _ForwardPicker({
    required this.owner,
    required this.sourceId,
    required this.messages,
    required this.onLoaded,
  });

  final String owner;
  final String sourceId;
  final List<ChatMessage> messages;
  final ValueChanged<ForwardDirectory> onLoaded;

  @override
  State<_ForwardPicker> createState() => _ForwardPickerState();
}

class _ForwardPickerState extends State<_ForwardPicker> {
  late Future<ForwardDirectory> _directory = _load();

  Future<ForwardDirectory> _load() async {
    final directory = await ForwardDirectory.load(
      widget.owner,
      widget.sourceId,
      widget.messages,
      AppLocalizations.of(context),
    );
    if (mounted) widget.onLoaded(directory);
    return directory;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FutureBuilder<ForwardDirectory>(
      future: _directory,
      builder: (context, snapshot) {
        final directory = snapshot.data;
        if (directory != null) {
          return NChatForwardSheet(
            messages: widget.messages,
            targets: directory.targets,
            privateSource: directory.privateSource,
            onSave: () async {
              if (ChatService.instance.uid != widget.owner) return;
              final saved = await SavedMessages.addAll(
                settings: NChatSettings.instance,
                owner: widget.owner,
                room: widget.sourceId,
                messages: widget.messages.reversed.map((message) => message.id),
              );
              if (!mounted ||
                  ChatService.instance.uid != widget.owner ||
                  ModalRoute.of(context)?.isCurrent != true)
                return;
              if (saved) {
                if (NChatSettings.instance.syncing) {
                  AppNotification.info(loc.nsOfflinePending);
                } else {
                  AppNotification.success(loc.homeSaved);
                }
                Navigator.of(context).pop();
              } else {
                final error = NChatSettings.instance.syncError;
                AppNotification.error(
                  error == null
                      ? loc.nchatAccountSaveFailed
                      : novaErrorText(
                          loc,
                          error,
                          fallback: loc.nchatAccountSaveFailed,
                        ),
                );
              }
            },
            senderNameOf: directory.senderName,
            previewOf: (message) => messagePreview(loc, message),
            wallpaperId: ChatService.instance.wallpaperOf(widget.sourceId),
          );
        }
        return Scaffold(
          backgroundColor: context.appColors.background,
          appBar: FluentAppBar(
            title: loc.msgForwardTo,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          body: SafeArea(
            child: Center(
              child: snapshot.hasError
                  ? SingleChildScrollView(
                      padding: AppSpacing.cardInsets,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            snapshot.error is ChatAccessDenied
                                ? loc.nfwdRestricted
                                : loc.nfwdLoadFailed,
                            textAlign: TextAlign.center,
                            style: AppTypography.bodySub,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          AppButton.secondary(
                            label: loc.retry,
                            icon: AppIcons.refresh,
                            onPressed: () => setState(() {
                              _directory = _load();
                            }),
                          ),
                        ],
                      ),
                    )
                  : CircularProgressIndicator(
                      semanticsLabel: loc.nfwdRecipients,
                      color: AppTokens.accent,
                    ),
            ),
          ),
        );
      },
    );
  }
}
