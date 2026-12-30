part of 'requestCommentThread.dart';

String _deletedLabel(AppLocalizations loc) =>
    loc.localeName.startsWith('id') ? 'Komentar dihapus' : 'Comment deleted';

enum _CommentAction { reply, edit, delete, pin, copy }

/// A single sliver, including expanded replies. No eager subtree per root.
class RequestThreadList extends StatelessWidget {
  const RequestThreadList({
    super.key,
    required this.threads,
    required this.expanded,
    required this.onExpand,
    required this.rowBuilder,
  });

  final List<RequestThread> threads;
  final Set<String> expanded;
  final ValueChanged<String> onExpand;
  final Widget Function(BuildContext, RequestComment, bool root, bool rail)
  rowBuilder;

  static const _preview = 2;

  @override
  Widget build(BuildContext context) {
    final rows = <(RequestThread, int)>[];
    for (final thread in threads) {
      final count = expanded.contains(thread.root.id)
          ? thread.replyCount
          : thread.replyCount.clamp(0, _preview);
      rows.add((thread, -1));
      for (var i = 0; i < count; i++) {
        rows.add((thread, i));
      }
      if (thread.replyCount > _preview) rows.add((thread, thread.replyCount));
    }
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (thread, reply) = rows[index];
        final id = thread.root.id;
        final open = expanded.contains(id);
        if (reply == thread.replyCount) {
          final loc = AppLocalizations.of(context);
          return Padding(
            padding: const EdgeInsetsDirectional.only(start: 24, bottom: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                expanded: open,
                child: AppButton.subtle(
                  icon: open ? AppIcons.arrowUp01 : AppIcons.arrowDown01,
                  label: open
                      ? loc.reqCommentHideReplies
                      : loc.reqCommentShowReplies(thread.replyCount - _preview),
                  onPressed: () => onExpand(id),
                ),
              ),
            ),
          );
        }
        final root = reply == -1;
        final comment = root ? thread.root : thread.replies[reply];
        final rail = reply + 1 < thread.replyCount;
        if (!comment.deleted) return rowBuilder(context, comment, root, rail);
        return Padding(
          key: ValueKey(comment.id),
          padding: EdgeInsetsDirectional.fromSTEB(root ? 0 : 24, 12, 0, 12),
          child: Text(
            _deletedLabel(AppLocalizations.of(context)),
            style: context.appColors.typography.bodySub,
          ),
        );
      },
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({
    super.key,
    required this.comment,
    required this.root,
    required this.rail,
    required this.mine,
    required this.canModerate,
    required this.busy,
    required this.online,
    required this.canCompose,
    required this.onAction,
    required this.onShare,
    required this.pendingLike,
    required this.liked,
    required this.onLike,
  });

  final RequestComment comment;
  final bool root;
  final bool rail;
  final bool mine;
  final bool canModerate;
  final bool busy;
  final bool online;
  final bool canCompose;
  final ValueChanged<_CommentAction> onAction;
  final ValueChanged<Rect> onShare;
  final bool? pendingLike;
  final Future<bool>? liked;
  final ValueChanged<bool?> onLike;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final text = colors.typography;
    final avatar = root ? 36.0 : 28.0;
    final active = !busy && online;
    final name = comment.nickname.isEmpty ? loc.reqAnon : comment.nickname;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: root ? 0 : 24),
      child: Stack(
        children: [
          if (rail)
            PositionedDirectional(
              start: avatar / 2 - 1,
              top: avatar + 12,
              bottom: 0,
              child: ColoredBox(
                color: colors.stroke,
                child: const SizedBox(width: 2),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: FluentAvatar(
                  avatar: comment.avatar,
                  name: name,
                  userId: comment.uid,
                  size: avatar,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              NovaIdentityName(
                                uid: comment.uid,
                                size: 16,
                                child: Text(
                                  name,
                                  style: text.bodyStrong,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (comment.createdAt != null)
                                Text(
                                  relativeTimeLabel(loc, comment.createdAt!),
                                  style: text.caption,
                                ),
                              if (comment.isEdited)
                                Text(loc.reqCommentEdited, style: text.caption),
                              if (comment.pinned)
                                AppIcon(
                                  AppIcons.pin,
                                  size: AppIconSize.sm,
                                  color: colors.accent,
                                  semanticLabel: loc.reqCommentPinned,
                                ),
                            ],
                          ),
                        ),
                        if (busy)
                          const SizedBox.square(
                            dimension: 48,
                            child: Center(child: AppLoading()),
                          )
                        else
                          _menu(context, loc),
                      ],
                    ),
                    if (comment.isReply && comment.replyToName.isNotEmpty)
                      Text(
                        loc.reqCommentReplyingTo('@${comment.replyToName}'),
                        style: text.caption.copyWith(color: colors.accent),
                      ),
                    Text(comment.text, style: text.body),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!mine || comment.likeCount > 0)
                          FutureBuilder<bool>(
                            future: liked,
                            builder: (context, snapshot) {
                              if (snapshot.hasError) {
                                return AppIconButton(
                                  icon: AppIcons.refresh,
                                  tooltip: loc.retry,
                                  onPressed: active ? () => onLike(null) : null,
                                );
                              }
                              final selected =
                                  pendingLike ??
                                  (liked != null && snapshot.data == true);
                              final id = loc.localeName.startsWith('id');
                              final label = selected
                                  ? (id ? 'Batal suka' : 'Unlike')
                                  : (id ? 'Suka' : 'Like');
                              return _CommentButton(
                                icon: AppIcons.favourite,
                                tooltip: label,
                                label: comment.likeCount == 0
                                    ? ''
                                    : '${comment.likeCount}',
                                selected: selected,
                                onPressed:
                                    !active ||
                                        mine ||
                                        snapshot.connectionState ==
                                            ConnectionState.waiting
                                    ? null
                                    : () => onLike(!selected),
                              );
                            },
                          ),
                        _CommentButton(
                          icon: AppIcons.comment01,
                          label: loc.reqCommentReply,
                          tooltip: loc.reqCommentReply,
                          onPressed: active && canCompose
                              ? () => onAction(_CommentAction.reply)
                              : null,
                        ),
                        _CommentButton(
                          icon: AppIcons.share08,
                          label: comment.shareCount == 0
                              ? ''
                              : '${comment.shareCount}',
                          tooltip: loc.wssShare,
                          onPressed: active
                              ? () {
                                  final box =
                                      context.findRenderObject() as RenderBox;
                                  onShare(
                                    box.localToGlobal(Offset.zero) & box.size,
                                  );
                                }
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context, AppLocalizations loc) {
    final colors = context.appColors;
    return PopupMenuButton<_CommentAction>(
      tooltip: loc.navMore,
      icon: AppIcon(
        AppIcons.moreHorizontal,
        size: AppIconSize.sm,
        color: colors.textSub,
      ),
      color: colors.sheet,
      popUpAnimationStyle: AppAnimations.disabled(context)
          ? AnimationStyle.noAnimation
          : null,
      onSelected: onAction,
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _CommentAction.copy,
          child: Text(loc.reqCommentCopy),
        ),
        if (canCompose)
          PopupMenuItem(
            value: _CommentAction.reply,
            child: Text(loc.reqCommentReply),
          ),
        if (mine && canCompose)
          PopupMenuItem(
            value: _CommentAction.edit,
            child: Text(loc.reqCommentEdit),
          ),
        if (online && canModerate && !comment.isReply)
          PopupMenuItem(
            value: _CommentAction.pin,
            child: Text(
              comment.pinned ? loc.reqCommentUnpin : loc.reqCommentPin,
            ),
          ),
        if (online && (mine || canModerate))
          PopupMenuItem(
            value: _CommentAction.delete,
            child: Text(
              loc.reqCommentDelete,
              style: colors.typography.body.copyWith(color: colors.danger),
            ),
          ),
      ],
    );
  }
}

class _CommentButton extends StatelessWidget {
  const _CommentButton({
    required this.icon,
    required this.tooltip,
    required this.label,
    required this.onPressed,
    this.selected,
  });

  final Object icon;
  final String tooltip;
  final String label;
  final VoidCallback? onPressed;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final color = selected == true ? colors.danger : colors.textSub;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onPressed != null,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(
                  icon,
                  color: color,
                  size: AppIconSize.sm,
                  active: selected == true,
                ),
                if (label.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      label,
                      style: colors.typography.caption.copyWith(color: color),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
