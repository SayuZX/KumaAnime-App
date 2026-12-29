import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/commons/relativeTime.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

part 'requestCommentRow.dart';

class RequestDiscussion extends StatefulWidget {
  const RequestDiscussion({
    super.key,
    required this.request,
    required this.online,
    required this.canModerate,
    required this.header,
  });

  final ContentRequest request;
  final bool online;
  final bool canModerate;
  final Widget header;

  @override
  State<RequestDiscussion> createState() => _RequestDiscussionState();
}

class _RequestDiscussionState extends State<RequestDiscussion> {
  static const _batch = 50;
  final _service = AnimeRequestService.instance;
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _expanded = <String>{};
  final _busy = <String>{};
  final _likes = <String, Future<bool>>{};
  final _pendingLikes = <String, bool>{};
  final _discussionStart = GlobalKey();
  StreamSubscription<List<RequestComment>>? _subscription;
  List<RequestComment> _comments = const [];
  List<RequestThread> _threads = const [];
  RequestCommentSort _sort = RequestCommentSort.newest;
  int _limit = _batch;
  bool _loading = false;
  bool _hasMore = false;
  Object? _error;
  RequestComment? _replyTo;
  RequestComment? _editing;
  String _draft = '';
  bool _sending = false;

  String get _id => widget.request.id;

  @override
  void initState() {
    super.initState();
    if (widget.online) _watch();
  }

  @override
  void didUpdateWidget(RequestDiscussion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.online == oldWidget.online) return;
    if (widget.online) {
      _watch();
    } else {
      _subscription?.cancel();
      _loading = false;
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _watch() {
    _subscription?.cancel();
    _loading = true;
    _error = null;
    _subscription = _service.watchComments(_id, limit: _limit + 1).listen(
      (comments) {
        setState(() {
          _loading = false;
          _error = null;
          _hasMore = comments.length > _limit;
          _comments = _hasMore ? comments.sublist(1) : comments;
          _threads = _service.buildThreads(_comments, sort: _sort);
          final target = _editing ?? _replyTo;
          if (target == null || _sending) return;
          final current = _comments
              .where((comment) => comment.id == target.id)
              .firstOrNull;
          // A parent can fall outside the moving limit without being deleted.
          if (current == null && _hasMore) return;
          if (current == null || current.deleted) {
            _clearTarget();
            AppNotification.info(_deletedLabel(AppLocalizations.of(context)));
          } else if (_editing == null) {
            _replyTo = current;
          }
        });
      },
      onError: (Object error) => setState(() {
        _loading = false;
        _error = error;
      }),
    );
  }

  void _clearTarget() {
    if (_editing != null) {
      _editing = null;
      _input.text = _draft;
      _draft = '';
    } else {
      _replyTo = null;
    }
  }

  void _compose(RequestComment comment, {bool edit = false}) {
    if (_sending || !widget.online) return;
    setState(() {
      if (edit) {
        if (_editing == null) _draft = _input.text;
        _editing = comment;
        _input.text = comment.text;
      } else {
        if (_editing != null) _clearTarget();
        _replyTo = comment;
      }
    });
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final value = _input.text.trim();
    if (_sending || value.isEmpty || !widget.online) return;
    final loc = AppLocalizations.of(context);
    if (value.length > 2000) {
      AppNotification.error(
        loc.localeName.startsWith('id')
            ? 'Komentar maksimal 2000 karakter'
            : 'Comments are limited to 2000 characters',
      );
      return;
    }
    final edit = _editing;
    final parent = _replyTo;
    setState(() => _sending = true);
    try {
      if (edit == null) {
        await _service.addComment(_id, value, parent: parent);
      } else {
        await _service.editComment(_id, edit.id, value);
      }
      if (!mounted) return;
      _focus.unfocus();
      setState(() {
        if (edit == null) {
          _input.clear();
          if (parent != null) _expanded.add(parent.threadId);
        }
        _clearTarget();
      });
      AppNotification.success(
        edit == null ? loc.reqCommentSent : loc.reqCommentEditSaved,
      );
      if (edit == null &&
          parent == null &&
          _sort == RequestCommentSort.newest) {
        final start = _discussionStart.currentContext;
        if (start != null) {
          Scrollable.ensureVisible(
            start,
            duration: AppAnimations.disabled(context)
                ? Duration.zero
                : AppAnimations.normal,
            curve: AppAnimations.curve,
          );
        }
      }
    } catch (error) {
      if (mounted) AppNotification.error(requestFailure(loc, error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _perform(
    RequestComment comment,
    Future<void> Function() action,
  ) async {
    if (!_busy.add(comment.id)) return;
    setState(() {});
    try {
      await action();
    } catch (error) {
      if (mounted)
        AppNotification.error(
          requestFailure(AppLocalizations.of(context), error),
        );
    } finally {
      if (mounted) setState(() => _busy.remove(comment.id));
    }
  }

  Future<void> _share(RequestComment comment, Rect anchor) async {
    final loc = AppLocalizations.of(context);
    final name = comment.nickname.isEmpty ? loc.reqAnon : comment.nickname;
    final requestId = _id;
    final result = await SharePlus.instance.share(
      ShareParams(
        text: '$name: “${comment.text}” — ${widget.request.title} · Nova',
        sharePositionOrigin: anchor,
      ),
    );
    if (result.status == ShareResultStatus.success) {
      await _service.recordCommentShare(requestId, comment.id);
    }
  }

  Future<void> _delete(RequestComment comment) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.localeName.startsWith('id')
          ? 'Hapus komentar?'
          : 'Delete comment?',
      body: comment.replyCount == 0
          ? null
          : loc.localeName.startsWith('id')
          ? 'Semua balasannya juga akan dihapus.'
          : 'This will also delete all replies.',
      confirmLabel: loc.reqCommentDelete,
      cancelLabel: loc.reqCommentCancel,
      danger: true,
    );
    if (!confirmed || !mounted) return;
    await _service.deleteComment(_id, comment.id);
    if (!mounted || _sending) return;
    if (_replyTo?.id == comment.id) _replyTo = null;
    if (_editing?.id == comment.id) _clearTarget();
  }

  Future<void> _act(_CommentAction action, RequestComment comment) async {
    if (!mounted) return;
    switch (action) {
      case _CommentAction.reply:
        _compose(comment);
      case _CommentAction.edit:
        _compose(comment, edit: true);
      case _CommentAction.delete:
        await _perform(comment, () => _delete(comment));
      case _CommentAction.pin:
        await _perform(
          comment,
          () => _service.setCommentPinned(_id, comment.id, !comment.pinned),
        );
      case _CommentAction.copy:
        final loc = AppLocalizations.of(context);
        await _perform(comment, () async {
          await Clipboard.setData(ClipboardData(text: comment.text));
          if (mounted) AppNotification.success(loc.reqCommentCopied);
        });
    }
  }

  Future<bool>? _likeState(RequestComment comment) {
    if (comment.likeCount == 0 ||
        comment.deleted ||
        comment.uid == _service.uid ||
        !widget.online) {
      return null;
    }
    return _likes.putIfAbsent(
      comment.id,
      () => _service.hasLikedComment(_id, comment.id),
    );
  }

  void _setLike(RequestComment comment, bool? liked) {
    if (liked == null) {
      setState(() => _likes.remove(comment.id));
      return;
    }
    _perform(comment, () async {
      _pendingLikes[comment.id] = liked;
      try {
        final result = await _service.setCommentLike(_id, comment.id, liked);
        _likes[comment.id] = Future.value(result);
      } finally {
        _pendingLikes.remove(comment.id);
      }
    });
  }

  Future<void> _sortComments() async {
    final loc = AppLocalizations.of(context);
    final next = await AppBottomSheet.choose<RequestCommentSort>(
      context,
      title: loc.localeName.startsWith('id')
          ? 'Urutkan komentar'
          : 'Sort comments',
      choices: {
        for (final sort in RequestCommentSort.values)
          sort: _sortLabel(loc, sort),
      },
      selected: _sort,
    );
    if (!mounted || next == null || next == _sort) return;
    setState(() {
      _sort = next;
      _threads = _service.buildThreads(_comments, sort: next);
    });
  }

  String _sortLabel(AppLocalizations loc, RequestCommentSort sort) =>
      switch (sort) {
        RequestCommentSort.newest => loc.reqCommentSortNewest,
        RequestCommentSort.oldest => loc.reqCommentSortOldest,
        RequestCommentSort.top => loc.reqCommentSortTop,
      };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = context.appColors.typography;
    final gutter = MediaQuery.sizeOf(context).width >= 600 ? 24.0 : 16.0;
    final canSend = widget.online && !_sending;
    return LayoutBuilder(
      builder: (context, bounds) => Column(
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(child: widget.header),
                  SliverToBoxAdapter(
                    child: Wrap(
                      key: _discussionStart,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            '${loc.reqComments} · ${widget.request.commentCount}',
                            style: text.subtitle,
                          ),
                        ),
                        if (_threads.isNotEmpty)
                          AppButton.text(
                            label: _sortLabel(loc, _sort),
                            icon: AppIcons.sortByDown01,
                            onPressed: _sortComments,
                          ),
                      ],
                    ),
                  ),
                  if (_threads.isNotEmpty)
                    RequestThreadList(
                      threads: _threads,
                      expanded: _expanded,
                      onExpand: (id) => setState(() {
                        if (!_expanded.remove(id)) _expanded.add(id);
                      }),
                      rowBuilder: (context, comment, root, rail) => _CommentRow(
                        key: ValueKey(comment.id),
                        comment: comment,
                        root: root,
                        rail: rail,
                        mine: _service.uid == comment.uid,
                        canModerate: widget.canModerate,
                        online: widget.online,
                        busy: _busy.contains(comment.id),
                        canCompose: canSend,
                        onAction: (action) => _act(action, comment),
                        onShare: (anchor) =>
                            _perform(comment, () => _share(comment, anchor)),
                        pendingLike: _pendingLikes[comment.id],
                        liked: _likeState(comment),
                        onLike: (liked) => _setLike(comment, liked),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        children: [
                          if (_loading && _comments.isEmpty)
                            const KumaShimmer(
                              child: Row(
                                children: [
                                  ShimmerCircle(size: 36),
                                  SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ShimmerBox(width: 112, height: 12),
                                        SizedBox(height: 8),
                                        ShimmerBox(height: 14),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (_loading)
                            const AppLoading()
                          else if (widget.online && _error != null) ...[
                            Text(
                              requestFailure(loc, _error!),
                              style: text.bodySub,
                            ),
                            AppButton.subtle(
                              label: loc.retry,
                              onPressed: () => setState(_watch),
                            ),
                          ] else if (widget.online && _comments.isEmpty) ...[
                            Text(
                              loc.reqCommentEmptyTitle,
                              style: text.bodyStrong,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              loc.reqCommentEmptyBody,
                              style: text.bodySub,
                              textAlign: TextAlign.center,
                            ),
                          ] else if (widget.online && _hasMore)
                            AppButton.secondary(
                              label: loc.loadMore,
                              onPressed: () => setState(() {
                                _limit += _batch;
                                _watch();
                              }),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.online || _input.text.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: bounds.maxHeight * .65),
              child: SingleChildScrollView(
                reverse: true,
                child: _composer(context, gutter, canSend),
              ),
            ),
        ],
      ),
    );
  }

  Widget _composer(BuildContext context, double gutter, bool enabled) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final target = _editing ?? _replyTo;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.stroke)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (target != null)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _editing != null
                            ? loc.reqCommentEdit
                            : loc.reqCommentReplyingTo(target.nickname),
                        style: colors.typography.bodyStrong.copyWith(
                          color: colors.accent,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        target.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.caption,
                      ),
                    ],
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.cancel01,
                  tooltip: loc.reqCommentCancel,
                  onPressed: _sending ? null : () => setState(_clearTarget),
                ),
              ],
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  focusNode: _focus,
                  readOnly: !enabled,
                  style: colors.typography.body,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    hintText: loc.reqCommentHint,
                    hintStyle: colors.typography.bodySub,
                    counterText: '',
                    filled: true,
                    fillColor: colors.layer,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_sending)
                const SizedBox.square(
                  dimension: 48,
                  child: Center(child: AppLoading()),
                )
              else
                ValueListenableBuilder(
                  valueListenable: _input,
                  builder: (context, value, _) => AppIconButton(
                    icon: _editing == null ? AppIcons.sent : AppIcons.tick02,
                    tooltip: _editing == null ? loc.ncSend : loc.reqCommentSave,
                    filled: true,
                    onPressed: enabled && value.text.trim().isNotEmpty
                        ? _send
                        : null,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
