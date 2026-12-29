import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/widgets/inbox_navigation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import 'appearance_look.dart';
import 'wallpaper.dart';

class NChatAppearancePreview extends StatelessWidget {
  const NChatAppearancePreview({
    super.key,
    this.room,
    this.values,
    this.dark,
    this.gallery,
    this.expanded = false,
    this.inbox = false,
    this.onOpenConversation,
  });
  final String? room;
  final Map<String, Object>? values;
  final bool? dark;
  final Uint8List? gallery;
  final bool expanded;
  final bool inbox;
  final VoidCallback? onOpenConversation;

  @override
  Widget build(BuildContext context) => NChatAppearanceScope(
    room: room,
    preview: values,
    previewDark: dark,
    child: Builder(builder: _content),
  );

  Widget _content(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final look = NChatLook.of(context);
    final stamp = DateTime.now();
    if (inbox && onOpenConversation != null) {
      return _InboxPreview(onOpenConversation: onOpenConversation!);
    }
    final preview = NChatBackdrop(
      gallery: gallery,
      child: ListView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: [
          IgnorePointer(
            child: Column(
              children: [
                NChatBubble(
                  message: ChatMessage(
                    id: 'preview-in',
                    senderId: '',
                    text: loc.naPreviewIn,
                    createdAt: stamp.subtract(const Duration(minutes: 2)),
                  ),
                  mine: false,
                  delivery: NChatDelivery.delivered,
                  showSender: true,
                  senderName: loc.naPreviewName,
                  showTail: !expanded || !look.groupMessages,
                ),
                if (expanded)
                  NChatBubble(
                    message: ChatMessage(
                      id: 'preview-next',
                      senderId: '',
                      text: loc.naPreviewNext,
                      createdAt: stamp.subtract(const Duration(minutes: 1)),
                    ),
                    mine: false,
                    delivery: NChatDelivery.delivered,
                    showSender: true,
                    senderName: loc.naPreviewName,
                    joinedAbove: look.groupMessages,
                  ),
                NChatBubble(
                  message: ChatMessage(
                    id: 'preview-out',
                    senderId: '',
                    text: loc.naPreviewOut,
                    createdAt: stamp,
                  ),
                  mine: true,
                  delivery: NChatDelivery.read,
                  myUid: 'preview',
                  replyName: expanded ? loc.naPreviewName : '',
                  replyText: expanded ? loc.naPreviewIn : '',
                  reactions: {
                    if (values?['quickReaction'] case final String reaction
                        when reaction.isNotEmpty)
                      reaction: const ['preview', 'other'],
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      label: loc.naPreview,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(expanded ? 0 : AppRadius.lg),
        child: SizedBox(
          height: expanded ? null : NChatTokens.previewHeight,
          child: preview,
        ),
      ),
    );
  }
}

class _InboxPreview extends StatefulWidget {
  const _InboxPreview({required this.onOpenConversation});
  final VoidCallback onOpenConversation;
  @override
  State<_InboxPreview> createState() => _InboxPreviewState();
}

class _InboxPreviewState extends State<_InboxPreview> {
  InboxSpace _active = InboxSpace.chats;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final now = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.now(),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Material(
      color: context.appColors.background,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: ListView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        children: [
          InboxNavigation(
            active: _active,
            indicators: const {},
            onSelected: (tab) => setState(() => _active = tab),
          ),
          NChatConversationTile(
            name: _active == InboxSpace.chats
                ? loc.naPreviewName
                : _active.label(loc),
            preview: loc.naPreviewOut,
            time: now,
            mine: true,
            kind: switch (_active) {
              InboxSpace.chats => NChatKind.direct,
              InboxSpace.groups || InboxSpace.clans => NChatKind.group,
              InboxSpace.communities => NChatKind.channel,
            },
            delivery: NChatDelivery.read,
            onTap: widget.onOpenConversation,
          ),
        ],
      ),
    );
  }
}
