import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/controllers/conversation_layout.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/voice_notes/voice_notes.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';

/// Album members remain distinct messages for actions, receipts and jumps.
/// Never join across an unread boundary, another sender or an edited caption.
List<ChatMessage> roomAlbum(
  List<ChatMessage> rows,
  int index,
  String unread, {
  List<PendingText> pending = const [],
}) {
  // Negative indices extend the reverse timeline without copying its history
  // or moving server indices used for jumps, unread markers and reactions.
  ChatMessage at(int i) =>
      i < 0 ? pending[pending.length + i].message : rows[i];
  final row = at(index);
  final album = row.extras['albumId'];
  if (album is! String || album.isEmpty) return const [];
  final day = row.createdAt?.toLocal();
  bool eligible(int i) {
    final m = at(i);
    return !m.deleted &&
        m.senderId == row.senderId &&
        m.extras['albumId'] == album &&
        (i < 0
            ? pending[pending.length + i].localPath.isNotEmpty
            : m.mediaUrl.isNotEmpty) &&
        (m.type == MessageType.image || m.type == MessageType.video) &&
        m.reactions.isEmpty &&
        m.isForwarded == row.isForwarded &&
        m.hidesForwardedSender == row.hidesForwardedSender &&
        m.forwardedSenderId == row.forwardedSenderId &&
        m.forwardedSenderName == row.forwardedSenderName;
  }

  bool joined(int newer) {
    final m = at(newer);
    return m.id != unread &&
        m.text.isEmpty &&
        (m.extras['forwardCaption'] ?? '') == '' &&
        m.replyToId.isEmpty &&
        eligible(newer) &&
        eligible(newer + 1) &&
        DateUtils.isSameDay(day, m.createdAt?.toLocal()) &&
        DateUtils.isSameDay(day, at(newer + 1).createdAt?.toLocal());
  }

  if (!eligible(index)) return const [];
  var start = index;
  while (start > -pending.length && joined(start - 1)) {
    start--;
  }
  start += ((index - start) ~/ 9) * 9;
  var end = start;
  while (end + 1 < rows.length && end - start < 8 && joined(end)) {
    end++;
  }
  if (end == start) return const [];
  return [for (var i = end; i >= start; i--) at(i)];
}

class NChatMessageList extends StatefulWidget {
  const NChatMessageList({
    super.key,
    required this.room,
    required this.owner,
    required this.controller,
    required this.messages,
    required this.pending,
    required this.loading,
    required this.indexOf,
    required this.pendingBuilder,
    required this.builder,
    required this.signature,
    required this.removing,
    required this.anchors,
    this.onViewport,
    required this.unread,
    required this.selecting,
  });
  final String room;
  final String owner;
  final String unread;
  final bool selecting;
  final ScrollController controller;
  final List<ChatMessage> messages;
  final List<PendingText> pending;
  final bool loading;
  final int? Function(String) indexOf;
  final Widget Function(PendingText, List<ChatMessage>, bool continuesSender)
      pendingBuilder;
  final Widget Function(int, List<ChatMessage>) builder;
  final Object Function(int, ChatMessage) signature;
  final Set<String> removing;
  final Map<String, BuildContext> anchors;
  final void Function(Iterable<String> ids)? onViewport;

  @override
  State<NChatMessageList> createState() => _MessageListState();
}

class _MessageListState extends State<NChatMessageList> {
  String? _enter;
  int _revision = 0;
  bool _viewportScheduled = false;
  Map<String, List<ChatMessage>>? _mountedAlbums;

  void _reportViewport() {
    if (widget.onViewport == null || _viewportScheduled) return;
    _viewportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportScheduled = false;
      if (mounted) widget.onViewport?.call(_mountedIds());
    });
  }

  Iterable<String> _mountedIds() sync* {
    final anchors = widget.anchors;
    final albums = _mountedAlbums;
    albums?.removeWhere((id, _) => !anchors.containsKey(id));
    for (final entry in anchors.entries) {
      // Slivers can lay out and discard intermediate rows during a long jump.
      if (!entry.value.mounted) continue;
      final id = entry.key;
      yield id;
      // A collapsed member has no anchor of its own but can cross a page edge.
      final album = albums?[id];
      if (album == null) continue;
      for (var i = 1; i < album.length; i++) {
        yield album[i].id;
      }
    }
  }

  @override
  void didUpdateWidget(NChatMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = widget.controller;
    final first = widget.messages.firstOrNull;
    final previous = oldWidget.messages.firstOrNull;
    final inserted = first != null && previous != null &&
        first.id != previous.id && widget.indexOf(previous.id) != null;
    _enter = inserted ? first.id : null;
    if (!controller.hasClients || controller.offset <= 32 ||
        widget.controller != oldWidget.controller ||
        widget.room != oldWidget.room ||
        !inserted && widget.messages.length == oldWidget.messages.length &&
            widget.pending.length == oldWidget.pending.length) return;
    // Measure one visible row before layout, not maxScrollExtent (an estimate
    // for variable-height lazy lists, especially when older pages arrive).
    final viewport = context.findRenderObject() as RenderBox?;
    if (viewport == null || !viewport.hasSize) return;
    for (final entry in widget.anchors.entries) {
      if (!entry.value.mounted || widget.indexOf(entry.key) == null) continue;
      final row = entry.value.findRenderObject() as RenderBox?;
      if (row == null || !row.attached || !row.hasSize) continue;
      final y = row.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (y < 0 || y > viewport.size.height) continue;
      final revision = ++_revision;
      final oldPixels = controller.offset;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            revision != _revision ||
            !controller.hasClients ||
            controller.offset != oldPixels ||
            !viewport.attached)
          return;
        final anchor = widget.anchors[entry.key];
        if (anchor == null || !anchor.mounted) return;
        final object = anchor.findRenderObject() as RenderBox?;
        if (object == null || !object.attached || !object.hasSize) return;
        final delta =
            y - object.localToGlobal(Offset.zero, ancestor: viewport).dy;
        if (delta.abs() > .5)
          controller.jumpTo(
            (oldPixels + delta).clamp(0.0, controller.position.maxScrollExtent),
          );
      });
      break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.messages;
    final pending = widget.pending;
    _reportViewport();
    return NChatVoiceQueue(
      conversationId: widget.room,
      messages: rows,
      child: ListView.builder(
        controller: widget.controller,
        reverse: true,
        scrollCacheExtent: switch (NChatPerformance.watch(context)) {
          NChatTier.lite => const ScrollCacheExtent.pixels(96),
          NChatTier.balanced => const ScrollCacheExtent.pixels(180),
          NChatTier.high => null,
        },
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        itemCount: rows.length + pending.length + (widget.loading ? 1 : 0),
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          final index = widget.indexOf(key.value);
          if (index != null) return index + pending.length;
          final staged = pending.indexWhere(
            (item) => item.message.id == key.value,
          );
          return staged < 0 ? null : staged;
        },
        itemBuilder: (context, position) {
          _reportViewport();
          final index = position - pending.length;
          if (index < 0) {
            final item = pending[position];
            final album = roomAlbum(
              widget.selecting ? const [] : rows,
              index,
              widget.unread,
              pending: pending,
            );
            if (album.isNotEmpty && album.first != item.message) {
              return SizedBox.shrink(key: ValueKey(item.message.id));
            }
            final older = position + 1 < pending.length
                ? pending[position + 1].message
                : rows.firstOrNull;
            return NChatMessageAnimation(
              key: ValueKey(item.message.id),
              mine: true,
              enter: item.saving || item.message.type == MessageType.sticker &&
                  !item.failed && !item.waiting && item.serverId == null,
              removing: false,
              child: widget.pendingBuilder(
                item,
                album,
                older != null &&
                    ConversationLayout.sameSenderRun(older, item.message, widget.unread),
              ),
            );
          }
          if (index == rows.length) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: SizedBox.square(
                  dimension: AppIconSize.md,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final row = rows[index];
          final album = widget.selecting
              ? const <ChatMessage>[]
              : roomAlbum(rows, index, widget.unread, pending: pending);
          if (album.isNotEmpty && album.first != row) {
            return SizedBox.shrink(key: ValueKey(row.id));
          }
          if (widget.onViewport != null && album.isNotEmpty) {
            (_mountedAlbums ??= {})[row.id] = album;
          } else {
            _mountedAlbums?.remove(row.id);
          }
          return _VisibleMessage(
            key: ValueKey(row.id),
            // Outbox controls can change without changing the message objects.
            signature: album.length > index + 1
                ? null
                : (
                    row,
                    widget.signature(index, album.lastOrNull ?? row),
                    album.isEmpty ? null : Object.hashAll(album),
                  ),
            builder: () => widget.builder(index, album),
            enter: _enter == row.id && row.senderId != widget.owner,
            mine: row.senderId == widget.owner,
            removing: widget.removing.contains(row.id),
          );
        },
      ),
    );
  }
}

/// Keep the widget instance only while mounted. An unchanged row doesn't
/// rebuild descendants when a neighbour receives a receipt or reaction.
class _VisibleMessage extends StatefulWidget {
  const _VisibleMessage({
    super.key,
    required this.signature,
    required this.builder,
    required this.enter,
    required this.mine,
    required this.removing,
  });
  final Object? signature;
  final Widget Function() builder;
  final bool enter;
  final bool mine;
  final bool removing;
  @override
  State<_VisibleMessage> createState() => _VisibleMessageState();
}

class _VisibleMessageState extends State<_VisibleMessage> {
  Widget? _row;
  late final bool _animateIn = widget.enter;

  @override
  void didUpdateWidget(_VisibleMessage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.signature == null || widget.signature != oldWidget.signature) {
      _row = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = _row ??= widget.builder();
    if (!_animateIn && !widget.removing) return row;
    return NChatMessageAnimation(
      mine: widget.mine,
      enter: _animateIn,
      removing: widget.removing,
      child: row,
    );
  }
}
