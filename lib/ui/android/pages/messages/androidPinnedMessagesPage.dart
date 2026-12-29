import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:kumaanime/features/nchat/widgets/room_pins.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class AndroidPinnedMessagesPage extends StatefulWidget {
  const AndroidPinnedMessagesPage({
    super.key,
    required this.pins,
    required this.room,
    required this.members,
    required this.messagesChanged,
    required this.hidden,
    required this.myUid,
    required this.peerName,
    required this.wallpaperId,
    required this.onUnpin,
    required this.onUnpinAll,
    required this.onLink,
    required this.onProfile,
  });

  final RoomPins pins;
  final ValueListenable<Conversation?> room;
  final RoomMembers members;
  final Listenable messagesChanged;
  final bool Function(String id) hidden;
  final String myUid;
  final String peerName;
  final String wallpaperId;
  final Future<void> Function(String id) onUnpin;
  final Future<void> Function() onUnpinAll;
  final ValueChanged<String> onLink;
  final ValueChanged<String> onProfile;

  @override
  State<AndroidPinnedMessagesPage> createState() =>
      _AndroidPinnedMessagesPageState();
}

class _AndroidPinnedMessagesPageState extends State<AndroidPinnedMessagesPage> {
  final _scroll = ScrollController();
  bool _busy = false;
  bool get _canManage => widget.room.value?.canPinInRoom(widget.myUid) == true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jumpToEnd() {
    if (!_scroll.hasClients) return;
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      return;
    }
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: NChatTokens.normal,
      curve: AppAnimations.curve,
    );
  }

  Future<void> _unpin([ChatMessage? message]) async {
    if (_busy || !_canManage) return;
    final loc = AppLocalizations.of(context);
    if (message == null) {
      final confirmed = await AppDialog.confirm(
        context,
        title: loc.ncUnpinAll,
        body: loc.ncUnpinAllConfirm,
        confirmLabel: loc.ncUnpinAll,
        cancelLabel: loc.ncCancel,
        danger: true,
      );
      if (!confirmed || !mounted || !_canManage) return;
    }
    setState(() => _busy = true);
    try {
      if (message == null) {
        await widget.onUnpinAll();
      } else {
        await widget.onUnpin(message.id);
      }
      if (mounted &&
          (message == null || widget.pins.messages.isEmpty) &&
          ModalRoute.of(context)?.isCurrent == true)
        Navigator.of(context).pop();
    } catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncActionFailed));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.room,
      widget.pins,
      widget.members.directory,
      widget.messagesChanged,
    ]),
    builder: (context, _) {
      final loc = AppLocalizations.of(context);
      final room = widget.room.value;
      if (room == null) {
        if (ModalRoute.isCurrentOf(context) == true) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && ModalRoute.of(context)?.isCurrent == true)
              Navigator.of(context).pop();
          });
        }
        return const Scaffold();
      }
      final items = widget.pins.messages;
      final date = DateFormat.yMMMd(loc.localeName);
      return Scaffold(
        backgroundColor: context.appColors.background,
        appBar: FluentAppBar(
          title: loc.ncPinnedCount(items.length),
          actions: [
            if (items.isNotEmpty)
              AppIconButton(
                icon: AppIcons.arrowDown01,
                tooltip: loc.ncJumpToLatest,
                size: kMinInteractiveDimension,
                onPressed: _jumpToEnd,
              ),
          ],
        ),
        body: NChatWallpaper.build(
          widget.wallpaperId,
          child: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NChatTokens.maxComposerWidth,
                ),
                child: Column(
                  children: [
                    if (widget.pins.failed)
                      ListTile(
                        title: Text(loc.ncChatSyncFailed),
                        trailing: AppButton.subtle(
                          label: loc.retry,
                          onPressed: widget.pins.retry,
                        ),
                      ),
                    Expanded(
                      child: items.isEmpty
                          ? Center(
                              child: Text(
                                widget.pins.loading
                                    ? loc.nchatLoading
                                    : widget.pins.failed
                                    ? ''
                                    : loc.msgNoPinned,
                                style: context.appColors.typography.bodySub,
                              ),
                            )
                          : ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.sm,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final message = items[index];
                                final time = message.createdAt;
                                return Column(
                                  key: ValueKey(message.id),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (time != null &&
                                        (index == 0 ||
                                            !DateUtils.isSameDay(
                                              time,
                                              items[index - 1].createdAt,
                                            )))
                                      NChatDateChip(date.format(time)),
                                    _bubble(loc, room, message),
                                  ],
                                );
                              },
                            ),
                    ),
                    if (_canManage && room.pinnedMessageIds.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: AppButton.secondary(
                          label: loc.ncUnpinAll,
                          icon: AppIcons.pinOff,
                          loading: _busy,
                          expand: true,
                          onPressed: _busy ? null : () => _unpin(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _bubble(AppLocalizations loc, Conversation room, ChatMessage message) {
    final mine = message.senderId == widget.myUid;
    final group = room.kind != 'direct';
    final hidden = widget.hidden(message.replyToId);
    final card = widget.members[message.senderId] ?? const <String, String>{};
    final name =
        card['nickname'] ?? message.extras['senderName']?.toString() ?? '';
    final bubble = GestureDetector(
      onTap: () => Navigator.of(context).pop(message.id),
      onLongPress: _canManage && !_busy ? () => _unpin(message) : null,
      child: NChatBubble(
        message: message,
        mine: mine,
        delivery: nchatReceipt(room, message.senderId, message.createdAt),
        conversationId: room.id,
        replyText: hidden ? '' : message.replyPreview,
        replyName: hidden
            ? ''
            : message.extras['replySenderName']?.toString() ?? '',
        reactions: message.reactions,
        myUid: widget.myUid,
        senderName: mine
            ? SocialService.instance.nickname
            : name.isNotEmpty
            ? name
            : group
            ? '?'
            : widget.peerName,
        roomSender: group && !mine
            ? RoomSender.resolve(room, message.senderId, card, loc)
            : null,
        showSender: group && !mine,
        onLinkTap: widget.onLink,
        mentions: widget.members.directory.value.byHandle,
        onProfile: group ? widget.onProfile : null,
      ),
    );
    if (!_canManage) return bubble;
    final unpin = AppIconButton(
      icon: AppIcons.pinOff,
      iconSize: AppIconSize.md,
      size: kMinInteractiveDimension,
      tooltip: loc.ncUnpin,
      onPressed: _busy ? null : () => _unpin(message),
    );
    return Row(
      children: [
        if (mine) unpin,
        Expanded(child: bubble),
        if (!mine) unpin,
      ],
    );
  }
}
