import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

import 'repository.dart';

class BoardReportButton extends StatefulWidget {
  const BoardReportButton({
    super.key,
    required this.repo,
    required this.post,
    this.comment,
  });
  final ProfileRepository repo;
  final String post;
  final String? comment;

  @override
  State<BoardReportButton> createState() => _BoardReportButtonState();
}

class _BoardReportButtonState extends State<BoardReportButton> {
  bool _busy = false;

  Future<void> _report() async {
    if (_busy || !widget.repo.current) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final reason = await AppDialog.input(
        context,
        title: loc.msgReport,
        hint: loc.msgReportReasonHint,
        confirmLabel: loc.msgReport,
        maxLines: 3,
      );
      if (reason == null || !mounted || !widget.repo.current) return;
      if (reason.isEmpty || reason.runes.length > 500) {
        AppNotification.warning(
          reason.isEmpty ? loc.msgReportReasonHint : loc.epTextTooLong,
        );
        return;
      }
      final ok = await widget.repo.save(
        context,
        widget.comment == null ? 'reportPost' : 'reportComment',
        {
          'id': widget.post,
          if (widget.comment case final comment?) 'commentId': comment,
          'reason': reason,
        },
      );
      if (ok && mounted) AppNotification.success(loc.msgReportSent);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppIconButton(
    icon: AppIcons.flag02,
    tooltip: AppLocalizations.of(context).msgReport,
    onPressed: _busy ? null : _report,
  );
}

Future<void> showProfileComments(
  BuildContext context,
  ProfileRepository repo,
  String id,
) async {
  await AppBottomSheet.show<void>(
    context,
    title: AppLocalizations.of(context).wssComments,
    scrollable: false,
    child: ProfileSession(
      repo: repo,
      child: _Comments(repo: repo, post: id),
    ),
  );
}

class _Comments extends StatefulWidget {
  const _Comments({required this.repo, required this.post});
  final ProfileRepository repo;
  final String post;
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  String? _replyId;
  String? _draft;
  bool _busy = false;
  bool _follow = false;
  bool _expanded = false;
  late final _revision = SocialService.instance
      .watchProfileDocument(widget.repo.uid)
      .map((doc) => doc == null ? null : (
        revision: doc['socialRevision'],
        allowed: doc['profileAccess']?['boardPrivacy'],
      ))
      .distinct();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (_busy || body.isEmpty) return;
    if (body.length > 1000 && body.runes.length > 1000) {
      AppNotification.warning(AppLocalizations.of(context).epTextTooLong);
      return;
    }
    setState(() => _busy = true);
    final ok = await widget.repo.save(context, 'comment', {
      'clientCommentId': _draft ??= ProfileRepository.draftId(),
      'id': widget.post,
      'body': body,
      if (_replyId != null) 'parent': _replyId,
    });
    if (!mounted) return;
    if (ok) {
      _text.clear();
      _draft = null;
      _replyId = null;
      _follow = true;
      _expanded = true;
    }
    setState(() => _busy = false);
  }

  Future<void> _delete(String id) async {
    if (!await confirmProfileDelete(context) || !mounted) return;
    final ok = await widget.repo.save(context, 'deleteComment', {
      'id': widget.post,
      'commentId': id,
    });
    if (mounted && ok && _replyId == id) setState(() => _replyId = null);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Object?>(
    stream: _revision,
    builder: (context, snapshot) {
      final loc = AppLocalizations.of(context);
      if (!widget.repo.current) return Text(loc.ahSignInAgain);
      if (snapshot.hasError) {
        return NovaFeedback(
          message: profileReadFailure(context, snapshot.error),
          error: true,
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting)
        return const Center(child: AppLoading());
      if (!snapshot.hasData) return NovaFeedback(message: loc.spUnavailable);
      return ProfileFeed(
        repo: widget.repo,
        revision: snapshot.data,
        action: 'comments',
        restricted: (feedback) => feedback,
        query: {'id': widget.post},
        fetchAll: _expanded,
        builder: (context, items, footer, refresh) {
          final byId = {for (final item in items) item['id']: item};
          final reply = byId[_replyId];
          if (reply == null && footer == null) _replyId = null;
          if (_follow && footer == null) {
            _follow = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _scroll.hasClients)
                _scroll.jumpTo(_scroll.position.maxScrollExtent);
            });
          }
          return Column(
            children: [
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  itemCount: items.length + 1,
                  itemBuilder: (context, index) {
                    if (index == items.length)
                      return footer ??
                          (items.isEmpty
                              ? Text(loc.spEmptyComments)
                              : const SizedBox.shrink());
                    final item = items[index];
                    final uid = item['uid'] as String;
                    final parent = byId[item['parent']];
                    final time = DateFormat.yMd(loc.localeName).add_jm().format(
                      DateTime.fromMillisecondsSinceEpoch(
                        item['createdAt'] as int,
                      ),
                    );
                    return Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: item['parent'] == '' ? 0 : AppSpacing.lg,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Author(key: ValueKey(uid), uid: uid, time: time),
                          if (item['parent'] != '')
                            Text(
                              parent?['body'] as String? ?? loc.spReplyMissing,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.appColors.typography.caption,
                            ),
                          Text(item['body'] as String),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: () {
                                  setState(
                                    () => _replyId = item['id'] as String,
                                  );
                                  _focus.requestFocus();
                                },
                                child: Text(loc.msgReply),
                              ),
                              if (uid != widget.repo.viewer)
                                BoardReportButton(
                                  key: ValueKey(item['id']),
                                  repo: widget.repo,
                                  post: widget.post,
                                  comment: item['id'] as String,
                                ),
                              if (widget.repo.self || uid == widget.repo.viewer)
                                AppIconButton(
                                  icon: AppIcons.delete02,
                                  tooltip: loc.msgDelete,
                                  onPressed: () =>
                                      _delete(item['id'] as String),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (reply != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        loc.spReplyTo(reply['body'] as String),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    AppIconButton(
                      icon: AppIcons.cancel01,
                      tooltip: loc.msgCancel,
                      onPressed: () => setState(() => _replyId = null),
                    ),
                  ],
                ),
              TextField(
                controller: _text,
                focusNode: _focus,
                enabled: !_busy && (_replyId == null || reply != null),
                maxLength: 1000,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: loc.spWriteComment,
                  suffixIcon: AppIconButton(
                    icon: AppIcons.sent,
                    tooltip: loc.ncSend,
                    onPressed: _busy ? null : _send,
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

class _Author extends StatefulWidget {
  const _Author({super.key, required this.uid, required this.time});
  final String uid, time;
  @override
  State<_Author> createState() => _AuthorState();
}

class _AuthorState extends State<_Author> {
  late final _stream = SocialService.instance.watchUserProfile(widget.uid);
  @override
  Widget build(BuildContext context) => StreamBuilder<UserProfile?>(
    stream: _stream,
    builder: (context, snapshot) {
      final user = snapshot.data;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: FluentAvatar(
          userId: user == null ? null : widget.uid,
          avatar: user?.avatar ?? '',
          name: user?.resolvedName ?? widget.uid,
          frameId: user?.avatarFrameId ?? '',
          decorationId: user?.avatarDecorationId ?? '',
          inChat: true,
        ),
        title: NovaIdentityName(
          uid: widget.uid,
          size: 16,
          child: Text(
            user?.resolvedName ?? widget.uid,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        subtitle: Text(widget.time),
      );
    },
  );
}
