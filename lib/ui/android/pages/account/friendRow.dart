part of 'androidFriendsPage.dart';

class FriendRow extends StatefulWidget {
  const FriendRow({
    required super.key,
    required this.entry,
    required this.owner,
    required this.discovery,
    required this.onPreview,
    required this.onHidden,
  });

  final FriendEntry entry;
  final String owner;
  final FriendDiscovery? discovery;
  final VoidCallback? onPreview;
  final VoidCallback onHidden;

  @override
  State<FriendRow> createState() => _FriendRowState();
}

class _FriendRowState extends State<FriendRow> with PeerProfile<FriendRow> {
  StreamSubscription<String>? _relationship;
  @override
  String get profileUid => _uid;
  Map<String, dynamic>? get _profile => peerDocument;
  bool _busy = false;
  String? _liveStatus;

  String get _uid => widget.entry.uid;
  String get _status => _liveStatus ?? widget.entry.status;
  bool get _current =>
      mounted && widget.owner == SocialService.instance.memberUid;
  String get _name => UserRead.nameOf(
    _profile ?? const {},
    widget.entry.nickname.isNotEmpty ? widget.entry.nickname : _uid,
  );
  String get _username => UserRead.str(
    _profile ?? const {},
    UserFields.username,
    widget.entry.username,
  );
  String get _avatar => _profile == null || _status == 'blocked'
      ? ''
      : UserRead.avatarOf(_profile!);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) {
      _relationship?.cancel();
      _relationship = null;
      return;
    }
    if (widget.discovery != null) {
      _relationship ??= SocialService.instance
          .watchFriendStatus(_uid)
          .listen(
            (status) {
              if (!_current) return;
              if (status == 'blocked' ||
                  status == 'unavailable' ||
                  (widget.discovery == FriendDiscovery.mutual &&
                      status != 'accepted') ||
                  (widget.discovery == FriendDiscovery.suggest &&
                      status.isNotEmpty)) {
                widget.onHidden();
              } else if (status != _liveStatus) {
                setState(() => _liveStatus = status);
              }
            },
            onError: (Object error) {
              Logs.app.log(
                '[FRIENDS] Status unavailable: ${error.runtimeType}',
              );
            },
          );
    }
  }

  @override
  void dispose() {
    _relationship?.cancel();
    super.dispose();
  }

  Future<void> _change(FriendAction action) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    try {
      await performFriendAction(context, _uid, action);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _preview() async {
    if (!_current || _busy) return;
    FocusScope.of(context).unfocus();
    widget.onPreview?.call();
    // Sending from a recommendation immediately removes this row. Keep the
    // profile's chat and full-profile exits attached to the enclosing feed.
    final host =
        context.findAncestorStateOfType<_FeedState>()?.context ?? context;
    await AndroidUserProfileSheet.show(
      host,
      peerUid: _uid,
      peerInfo: {
        'uid': _uid,
        'nickname': _name,
        'username': _username,
        'avatar': _avatar,
      },
    );
  }

  List<NChatMenuEntry> _menu(AppLocalizations loc) => [
    NChatMenuEntry(
      icon: AppIcons.userCircle,
      label: loc.msgViewProfile,
      onTap: _preview,
    ),
    NChatMenuEntry(
      icon: AppIcons.userMultiple,
      label: loc.friendsMutual,
      onTap: () => showMutualFriends(context, _uid),
    ),
    if (_status == 'accepted')
      NChatMenuEntry(
        icon: AppIcons.userRemove01,
        label: loc.friendsRemove,
        destructive: true,
        onTap: () => _change(FriendAction.remove),
      ),
    NChatMenuEntry(
      icon: AppIcons.userBlock01,
      label: loc.msgBlock,
      destructive: true,
      onTap: () => _change(FriendAction.block),
    ),
  ];

  Widget _controls(AppLocalizations loc) {
    if (_busy)
      return const SizedBox.square(
        dimension: 48,
        child: Center(child: AppLoading(size: 21)),
      );
    if (_status == 'blocked') {
      return AppIconButton(
        icon: AppIcons.userCheck01,
        tooltip: loc.msgUnblock,
        tonal: true,
        onPressed: () => _change(FriendAction.unblock),
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_status == 'incoming') ...[
          AppIconButton(
            icon: AppIcons.tick02,
            tooltip: loc.friendsAccept,
            filled: true,
            onPressed: () => _change(FriendAction.accept),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppIconButton(
            icon: AppIcons.cancel01,
            tooltip: loc.friendsDecline,
            tonal: true,
            onPressed: () => _change(FriendAction.decline),
          ),
        ] else if (_status == 'outgoing')
          AppIconButton(
            icon: AppIcons.cancel01,
            tooltip: loc.friendsCancel,
            tonal: true,
            onPressed: () => _change(FriendAction.cancel),
          )
        else if (_status.isEmpty)
          AppIconButton(
            icon: AppIcons.userAdd01,
            tooltip: loc.msgViewProfile,
            tonal: true,
            onPressed: _preview,
          ),
        NChatOverflowMenuButton(
          size: AppSpacing.touchTarget,
          tooltip: loc.showMore,
          entriesBuilder: () => _menu(loc),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final data = _profile ?? const <String, dynamic>{};
    final online = _status != 'blocked' && nchatOnline(data);
    final name = _name;
    final username = _username;
    final identity = Semantics(
      button: true,
      hint: loc.msgViewProfile,
      child: InkWell(
        onTap: _busy ? null : _preview,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              FluentAvatar(
                name: name,
                avatar: _avatar,
                size: 44,
                userId: _uid,
                inChat: true,
                draftPhoto: true,
                frameId: UserRead.str(data, UserFields.avatarFrameId),
                online: online,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.xs,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.bodyStrong,
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: NChatIdentityBadges(
                            verified: UserIdentity.isVerified(data),
                            role: UserRead.str(data, UserFields.role),
                            subscriberRole: nchatSubscriberRoleFrom(data),
                            clanTag: UserRead.str(data, 'clanId').isEmpty
                                ? ''
                                : UserRead.str(data, 'clanTag'),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      [
                        if (online) loc.ncOnline,
                        if (widget.discovery != null && _status == 'outgoing')
                          loc.friendsOutgoing,
                        if (widget.discovery == FriendDiscovery.search &&
                            _status == 'accepted')
                          loc.ncFriends,
                        if (widget.discovery == FriendDiscovery.search &&
                            _status == 'incoming')
                          loc.friendsIncoming,
                        if (username.isNotEmpty)
                          '@$username'
                        else if (name != _uid)
                          _uid,
                        if (!online && _status == 'accepted' && data.containsKey('online'))
                          loc.nchatAccountStatusOffline,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.caption.copyWith(
                        color: online ? colors.success : colors.textSub,
                      ),
                    ),
                    if (widget.entry.knownBy.isNotEmpty)
                      Text(
                        loc.friendsKnownBy(widget.entry.knownBy),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.caption,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppSurface(
        border: false,
        child: NovaNameplate(
          uid: _uid,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final controls = _controls(loc);
                final width = _status == 'incoming'
                    ? 152
                    : _status == 'accepted' || _status == 'blocked'
                    ? 48
                    : 96;
                if (constraints.maxWidth - width <
                    86 + MediaQuery.textScalerOf(context).scale(80)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      identity,
                      Align(alignment: Alignment.centerRight, child: controls),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: identity),
                    controls,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
