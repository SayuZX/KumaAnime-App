import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/relativeTime.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/models/bottomSheets/animeReportSheet.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

String socialKeyFor(int animeId, String title) {
  if (animeId > 0) return "anime:$animeId";
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'(^-+)|(-+$)'), '');
  return "title:${slug.isEmpty ? 'unknown' : slug}";
}

class WatchSocialSheet extends StatelessWidget {
  final int animeId;
  final String title;
  final VoidCallback onDownload;

  const WatchSocialSheet({
    super.key,
    required this.animeId,
    required this.title,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final socialKey = socialKeyFor(animeId, title);
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.88,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: WatchTitleDescription(animeId: animeId, title: title),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: WatchActionsBar(
                  socialKey: socialKey,
                  animeId: animeId,
                  title: title,
                  onDownload: onDownload),
            ),
            Divider(
                height: 1,
                color: context.appColors.textSub.withValues(alpha: 0.15)),
            Expanded(child: WatchCommentsView(socialKey: socialKey)),
          ],
        ),
      ),
    );
  }
}

class WatchSocialPanel extends StatelessWidget {
  final int animeId;
  final String title;
  final VoidCallback onDownload;

  const WatchSocialPanel({
    super.key,
    required this.animeId,
    required this.title,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final socialKey = socialKeyFor(animeId, title);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: WatchTitleDescription(animeId: animeId, title: title),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: WatchActionsBar(
              socialKey: socialKey,
              animeId: animeId,
              title: title,
              onDownload: onDownload),
        ),
        Divider(
            height: 1, color: context.appColors.textSub.withValues(alpha: 0.15)),
        Expanded(child: WatchCommentsView(socialKey: socialKey)),
      ],
    );
  }
}

class WatchTitleDescription extends StatefulWidget {
  final int animeId;
  final String title;

  const WatchTitleDescription(
      {super.key, required this.animeId, required this.title});

  @override
  State<WatchTitleDescription> createState() => _WatchTitleDescriptionState();
}

class _WatchTitleDescriptionState extends State<WatchTitleDescription> {
  String? _synopsis;
  String? _apiTitle;
  bool _loading = true;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.animeId <= 0) {
      setState(() => _loading = false);
      return;
    }
    try {
      final info = await DatabaseHandler(database: Databases.anilist)
          .getAnimeInfo(widget.animeId);
      if (!mounted) return;
      setState(() {
        _synopsis = info.synopsis;
        _apiTitle = info.title['english'] ?? info.title['romaji'];
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final desc = (_synopsis ?? '').trim();
    final displayTitle = (_apiTitle != null && _apiTitle!.trim().isNotEmpty)
        ? _apiTitle!
        : widget.title;
    return GestureDetector(
      onTap: desc.isEmpty ? null : () => setState(() => _expanded = !_expanded),
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            displayTitle,
            maxLines: _expanded ? 4 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: palette.text,
                fontSize: 17,
                fontWeight: FontWeight.bold,
                height: 1.3),
          ),
          if (_loading && widget.animeId > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(loc.wssLoadingDescription,
                  style: TextStyle(color: palette.textSub, fontSize: 12)),
            )
          else if (desc.isNotEmpty) ...[
            const SizedBox(height: 6),
            AppAnimatedSize(
              duration: AppAnimations.normal,
              alignment: Alignment.topCenter,
              child: Text(
                desc,
                maxLines: _expanded ? null : 2,
                overflow:
                    _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                style: TextStyle(
                    color: palette.textSub, fontSize: 13, height: 1.45),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _expanded ? loc.wssClose : loc.wssReadMore,
              style: TextStyle(
                  color: palette.text,
                  fontSize: 13,
                  fontWeight: FontWeight.bold),
            ),
          ],
        ],
      ),
    );
  }
}

class WatchActionsBar extends StatefulWidget {
  final String socialKey;
  final int animeId;
  final String title;
  final VoidCallback onDownload;

  const WatchActionsBar({
    super.key,
    required this.socialKey,
    required this.animeId,
    required this.title,
    required this.onDownload,
  });

  @override
  State<WatchActionsBar> createState() => _WatchActionsBarState();
}

class _WatchActionsBarState extends State<WatchActionsBar> {
  final _social = SocialService.instance;
  int _myVote = 0;

  late final Stream<Map<String, int>> _countsStream = _social.isReady
      ? _social.watchCounts(widget.socialKey)
      : const Stream<Map<String, int>>.empty();

  @override
  void initState() {
    super.initState();
    _loadVote();
  }

  Future<void> _loadVote() async {
    final vote = await _social.getMyVote(widget.socialKey);
    if (mounted) setState(() => _myVote = vote);
  }

  Future<void> _vote(int value) async {
    if (!_social.isReady) return;
    final owner = _social.uid;
    try {
      final applied = await _social.setVote(widget.socialKey, value);
      if (mounted && owner == _social.uid) setState(() => _myVote = applied);
    } on Exception {
      if (mounted && owner == _social.uid) {
        AppNotification.error(AppLocalizations.of(context).wssSocialUnavailable);
      }
    }
  }

  void _share() {
    final link = widget.animeId > 0
        ? "\nhttps://anilist.co/anime/${widget.animeId}"
        : "";
    SharePlus.instance.share(ShareParams(
        text: AppLocalizations.of(context).wssShareText(widget.title, link)));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: StreamBuilder<Map<String, int>>(
        stream: _countsStream,
        builder: (context, snapshot) {
          final likes = snapshot.data?['likes'] ?? 0;
          final dislikes = snapshot.data?['dislikes'] ?? 0;
          return Row(
            children: [
              _voteSegment(likes, dislikes),
              const SizedBox(width: 10),
              _pill(Icons.share_rounded, loc.wssShare, _share),
              const SizedBox(width: 10),
              _pill(Icons.download_rounded, loc.wssDownload, widget.onDownload),
              const SizedBox(width: 10),
              _pill(Icons.report_problem_rounded, 'Lapor', () {
                AnimeReportSheet.show(context,
                    animeId: widget.animeId, title: widget.title);
              }),
            ],
          );
        },
      ),
    );
  }

  Widget _voteSegment(int likes, int dislikes) {
    return Container(
      decoration: BoxDecoration(
          color: AppTokens.layer,
          borderRadius: BorderRadius.circular(30)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius:
                const BorderRadius.horizontal(left: Radius.circular(30)),
            onTap: () => _vote(1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                      _myVote == 1
                          ? Icons.thumb_up_alt_rounded
                          : Icons.thumb_up_alt_outlined,
                      size: 20,
                      color: _myVote == 1
                          ? AppTokens.accent
                          : AppTokens.text),
                  const SizedBox(width: 8),
                  Text("$likes",
                      style: TextStyle(
                          color: AppTokens.text, fontSize: 14)),
                ],
              ),
            ),
          ),
          Container(
              width: 1,
              height: 22,
              color: AppTokens.textSub.withValues(alpha: 0.25)),
          InkWell(
            borderRadius:
                const BorderRadius.horizontal(right: Radius.circular(30)),
            onTap: () => _vote(-1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                      _myVote == -1
                          ? Icons.thumb_down_alt_rounded
                          : Icons.thumb_down_alt_outlined,
                      size: 20,
                      color: _myVote == -1
                          ? AppTokens.accent
                          : AppTokens.text),
                  const SizedBox(width: 8),
                  Text("$dislikes",
                      style: TextStyle(
                          color: AppTokens.text, fontSize: 14)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
            color: AppTokens.layer,
            borderRadius: BorderRadius.circular(30)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: AppTokens.text),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(color: AppTokens.text, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

class WatchCommentsView extends StatefulWidget {
  final String socialKey;
  final bool showHeader;

  const WatchCommentsView(
      {super.key, required this.socialKey, this.showHeader = true});

  @override
  State<WatchCommentsView> createState() => _WatchCommentsViewState();
}

class _WatchCommentsViewState extends State<WatchCommentsView> {
  final _social = SocialService.instance;
  final _controller = TextEditingController();
  bool _sending = false;

  late final Stream<List<SocialComment>> _commentsStream = _social.isReady
      ? _social.watchComments(widget.socialKey)
      : const Stream<List<SocialComment>>.empty();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || !_social.isReady || _sending) return;
    setState(() => _sending = true);
    _controller.clear();
    try {
      await _social.addComment(widget.socialKey, text);
    } catch (e) {
      Logs.app.log("[SOCIAL] comment write failed: ${e.toString()}");
      _controller.text = text;
      if (mounted)
        AppNotification.error(
            AppLocalizations.of(context).wssCommentSendFailed(e.toString()));
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          if (widget.showHeader) ...[
            Text(AppLocalizations.of(context).wssComments,
                style: TextStyle(
                    color: context.appColors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
          ],
          Expanded(child: _list()),
          _input(),
          SizedBox(height: MediaQuery.of(context).padding.bottom + 8),
        ],
      ),
    );
  }

  Widget _list() {
    if (!_social.isReady) {
      return Center(
          child: Text(AppLocalizations.of(context).wssSocialUnavailable,
              style: TextStyle(color: AppTokens.textSub)));
    }
    return StreamBuilder<List<SocialComment>>(
      stream: _commentsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
              child: AppLoading(color: AppTokens.accent, size: 30));
        }
        final comments = snapshot.data ?? [];
        if (comments.isEmpty) {
          return Center(
            child: Text(AppLocalizations.of(context).wssNoComments,
                style: TextStyle(color: AppTokens.textSub, fontSize: 14)),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.only(top: 4),
          itemCount: comments.length,
          separatorBuilder: (_, __) => const SizedBox(height: 16),
          itemBuilder: (context, index) => _tile(comments[index]),
        );
      },
    );
  }

  Widget _tile(SocialComment comment) {
    final mine = comment.uid == _social.uid;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentAvatar(
          avatar: comment.avatar,
          name: comment.nickname,
          size: 36,
          userId: comment.uid,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: NovaIdentityName(
                      uid: comment.uid,
                      size: 16,
                      child: Text(
                        mine
                            ? AppLocalizations.of(context)
                                .wssCommentAuthorYou(comment.nickname)
                            : comment.nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppTokens.text,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  if (comment.createdAt != null) ...[
                    const SizedBox(width: 8),
                    Text(_relativeTime(comment.createdAt!),
                        style: TextStyle(
                            color: AppTokens.textSub, fontSize: 11)),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(comment.text,
                  style: TextStyle(
                      color: AppTokens.textSub, fontSize: 14, height: 1.4)),
            ],
          ),
        ),
      ],
    );
  }

  String _relativeTime(DateTime time) =>
      relativeTimeLabel(AppLocalizations.of(context), time);

  Widget _input() {
    if (!_social.isReady) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            minLines: 1,
            maxLines: 4,
            style: TextStyle(color: AppTokens.text),
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            decoration: InputDecoration(
              hintText: AppLocalizations.of(context).wssCommentHint,
              hintStyle: TextStyle(color: AppTokens.textSub, fontSize: 14),
              filled: true,
              fillColor: AppTokens.layer,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder(
          valueListenable: _controller,
          builder: (context, value, child) {
            final enabled = value.text.trim().isNotEmpty && !_sending;
            return IconButton.filled(
              onPressed: enabled ? _send : null,
              icon: const Icon(Icons.send_rounded),
              style: IconButton.styleFrom(
                backgroundColor: AppTokens.accent,
                foregroundColor: AppTokens.onAccent,
                disabledBackgroundColor:
                    AppTokens.accent.withValues(alpha: 0.3),
              ),
            );
          },
        ),
      ],
    );
  }
}
