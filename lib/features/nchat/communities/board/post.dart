part of '../space_board.dart';

const _reactions = {'like': AppIcons.thumbsUp, 'love': AppIcons.favourite, 'fire': AppIcons.fire};

class _Post extends StatefulWidget {
  const _Post({
    super.key,
    required this.board,
    required this.data,
    required this.ref,
    this.parent,
    this.expanded = false,
  });
  final _Board board;
  final _Data data;
  final NovaDocument ref;
  final String? parent;
  final bool expanded;

  @override
  State<_Post> createState() => _PostState();
}

class _PostState extends State<_Post> {
  _Board get board => widget.board;
  _Data get data => widget.data;
  String get kind => data['kind'] as String? ?? '';
  bool get comment => widget.parent != null;
  bool get mine => data['uid'] == board.uid;
  _Data get target => {'postId': widget.parent ?? widget.ref.id, if (comment) 'commentId': widget.ref.id};
  Stream<NovaSnapshot>? _response;
  bool _active = false;
  _Data? _pending;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = TickerMode.valuesOf(context).enabled;
    if (!_active || !board.writable) {
      _response = null;
    } else {
      _response ??= widget.ref.collection('responses').doc(board.uid).snapshots();
    }
  }

  @override
  void didUpdateWidget(_Post oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.board.writable != board.writable) {
      _response = _active && board.writable
          ? widget.ref.collection('responses').doc(board.uid).snapshots()
          : null;
    }
  }

  Future<void> _act(String action, [_Data values = const {}]) async {
    if (_busy || !mounted) return;
    final optimistic = action == 'react' || action == 'vote' || action == 'rsvp';
    setState(() {
      _busy = true;
      if (optimistic) _pending = values;
    });
    final ok = await board.submit(context, action, {...target, ...values});
    if (!mounted) return;
    setState(() {
      _busy = false;
      _pending = null;
    });
    if (ok && action == 'remove' && widget.expanded && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _report() async {
    final loc = AppLocalizations.of(context);
    final reason = await AppDialog.input(
      context,
      title: loc.msgReport,
      hint: loc.msgReportReasonHint,
      maxLines: 3,
      confirmLabel: loc.ncSend,
    );
    if (!mounted || reason == null || reason.trim().isEmpty || board.uid != SocialService.instance.memberUid)
      return;
    await applySpaceAction(
      context,
      board.room,
      'report',
      data: {...target, 'reason': reason.trim()},
      success: loc.msgReportSent,
    );
  }

  Future<String?> _removalReason() async {
    final social = SocialService.instance;
    if (board.uid != social.memberUid) return null;
    final profile = social.profile;
    bool staff(String role) => UserRole.fromString(role).hasAtLeast(UserRole.moderator);
    if (mine || (!staff(profile.role) && !profile.permissions.any(staff))) return '';
    final loc = AppLocalizations.of(context);
    final reason = await AppDialog.input(
      context,
      title: loc.msgDelete,
      hint: loc.ncStandingReason,
      confirmLabel: loc.msgDelete,
      maxLines: 4,
    );
    if (!mounted || reason == null || board.uid != social.memberUid) return null;
    if (reason.replaceAll(RegExp(r'\p{Cf}', unicode: true), '').trim().isEmpty ||
        reason.runes.length > 1000) {
      AppNotification.error(loc.ncStandingTextLimit);
      return null;
    }
    return reason.trim();
  }

  List<NChatMenuEntry> _menu() {
    final loc = AppLocalizations.of(context);
    final pinned = data['pinnedAt'] != null;
    final locked = data['locked'] == true;
    return [
      if (!comment && board.can('pin'))
        NChatMenuEntry(
          icon: pinned ? AppIcons.pinOff : AppIcons.pin,
          label: pinned ? loc.msgUnpin : loc.msgPin,
          onTap: () => _act('pin', {'enabled': !pinned}),
        ),
      if (!comment && board.can('moderate'))
        NChatMenuEntry(
          icon: locked ? AppIcons.squareUnlock02 : AppIcons.lock,
          label: locked
              ? context.spaceText('Unlock thread', 'Buka diskusi')
              : context.spaceText('Lock thread', 'Kunci diskusi'),
          onTap: () => _act('lock', {'enabled': !locked}),
        ),
      if (kind == 'poll' && data['closed'] != true && board.writable && (mine || board.can('moderate')))
        NChatMenuEntry(
          icon: AppIcons.checkList,
          label: loc.ncPollStop,
          onTap: () async {
            if (await AppDialog.confirm(
              context,
              title: loc.ncPollStopConfirm,
              confirmLabel: loc.ncPollStop,
              cancelLabel: loc.ncCancel,
            )) {
              await _act('close');
            }
          },
        ),
      if (!mine) NChatMenuEntry(icon: AppIcons.flag02, label: loc.msgReport, onTap: _report),
      if (board.writable && (mine || board.can('moderate')))
        NChatMenuEntry(
          icon: AppIcons.delete02,
          label: loc.msgDelete,
          destructive: true,
          onTap: () async {
            if (await AppDialog.confirm(
              context,
              title: comment
                  ? loc.msgDeleteConfirm
                  : context.spaceText(
                      'Delete this post and all comments?',
                      'Hapus postingan dan semua komentarnya?',
                    ),
              confirmLabel: loc.msgDelete,
              cancelLabel: loc.ncCancel,
              danger: true,
            ) && mounted) {
              final reason = await _removalReason();
              if (!mounted || reason == null || board.uid != SocialService.instance.memberUid) return;
              await _act('remove', {if (reason.isNotEmpty) 'reason': reason});
            }
          },
        ),
    ];
  }

  void _open() {
    NChatRoutes.push<void>(context, _Thread(board, widget.ref));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final title = data['title'] as String? ?? '';
    final name = data['name'] as String;
    final uid = data['uid'] as String;
    final body = data['body'] as String;
    final openable = !comment && !widget.expanded;
    final role = board.room.customRoles[board.room.memberRoles[uid]];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      onTap: openable ? _open : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    FluentAvatar(
                      avatar: data['avatar'] as String,
                      name: name,
                      userId: uid,
                      inChat: true,
                      size: 32,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          NovaIdentityName(
                            uid: uid,
                            child: NovaNameplate(
                              uid: uid,
                              inChat: true,
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: colors.typography.bodyStrong,
                              ),
                            ),
                          ),
                          Text(
                            _stamp(context, (data['createdAt'] as Timestamp).toDate()),
                            style: colors.typography.caption,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (data['pinnedAt'] != null)
                AppIcon(AppIcons.pin, color: colors.accent, size: AppIconSize.sm, semanticLabel: loc.msgPin),
              if (data['locked'] == true)
                AppIcon(
                  AppIcons.lock,
                  color: colors.textSub,
                  size: AppIconSize.sm,
                  semanticLabel: context.spaceText('Locked', 'Terkunci'),
                ),
              if (_busy)
                const Padding(padding: AppSpacing.cardInsets, child: AppLoading(size: 20))
              else if (board.writable || !mine)
                NChatOverflowMenuButton(size: 48, entriesBuilder: _menu),
            ],
          ),
          if (!comment || role != null)
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (!comment)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(_kind(context, kind).$2, color: colors.accent, size: AppIconSize.sm),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          _kind(context, kind).$1,
                          style: colors.typography.caption.copyWith(color: colors.accent),
                        ),
                      ),
                    ],
                  ),
                if (role != null)
                  Text(
                    '${role['badge'] ?? ''} ${role['name'] ?? ''}'.trim(),
                    style: colors.typography.caption.copyWith(
                      decoration: TextDecoration.underline,
                      decorationColor: spaceColor(role['color'] as String? ?? '', colors.accent),
                      decorationThickness: 2,
                    ),
                  ),
              ],
            ),
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(title, style: colors.typography.subtitle),
            ),
          if (body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                body,
                maxLines: openable ? 5 : null,
                overflow: openable ? TextOverflow.ellipsis : null,
                style: colors.typography.body,
              ),
            ),
          StreamBuilder<NovaSnapshot>(
            stream: _response,
            builder: (context, snapshot) {
              final personal = snapshot.data?.data();
              final ready = board.writable && snapshot.hasData && !snapshot.hasError && !_busy;
              final selected = _pending?['reaction'] ?? personal?['reaction'];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (kind == 'poll')
                    BoardBallot(
                      options: (data['options'] as List).cast<String>(),
                      votes: (data['votes'] as List).cast<int>(),
                      selected: (_pending?['option'] ?? personal?['option']) as int?,
                      closed: data['closed'] == true,
                      onVote: ready ? (index) => _act('vote', {'option': index}) : null,
                    ),
                  if (data['startsAt'] != null)
                    _Event(
                      data: data,
                      uid: board.uid,
                      post: widget.ref,
                      going: (_pending?['going'] ?? personal?['going']) == true,
                      onChange: ready ? (going) => _act('rsvp', {'going': going}) : null,
                    ),
                  if (snapshot.hasError)
                    AppButton.text(
                      label: loc.retry,
                      icon: AppIcons.refresh,
                      onPressed: () => setState(
                        () => _response = widget.ref.collection('responses').doc(board.uid).snapshots(),
                      ),
                    ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        children: [
                          for (final entry in _reactions.entries)
                            TextButton.icon(
                              onPressed: ready
                                  ? () => _act('react', {'reaction': selected == entry.key ? '' : entry.key})
                                  : null,
                              icon: AppIcon(
                                entry.value,
                                size: AppIconSize.sm,
                                active: selected == entry.key,
                                color: selected == entry.key ? colors.accent : colors.textSub,
                                semanticLabel: switch (entry.key) {
                                  'like' => context.spaceText('Like', 'Suka'),
                                  'love' => context.spaceText('Love', 'Cinta'),
                                  _ => context.spaceText('Fire', 'Keren'),
                                },
                              ),
                              style: TextButton.styleFrom(
                                minimumSize: const Size.square(48),
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                backgroundColor: selected == entry.key ? colors.accentSoft : null,
                              ),
                              label: Text(
                                '${data['reactions']?[entry.key] ?? 0}',
                                style: colors.typography.caption,
                              ),
                            ),
                        ],
                      ),
                      if (openable)
                        TextButton.icon(
                          onPressed: _open,
                          icon: const AppIcon(AppIcons.comment01, size: AppIconSize.sm),
                          label: Text(
                            '${data['commentCount']} ${loc.wssComments}',
                            style: colors.typography.caption,
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
