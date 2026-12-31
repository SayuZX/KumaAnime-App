import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/clans/clan_guild.dart';
import 'package:kumaanime/features/nchat/communities/space_board.dart';
import 'package:kumaanime/features/nchat/moderation/room_reason.dart';
import 'package:kumaanime/features/nchat/moderation/space_activity.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/globalBusyBar.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanLeaderboardPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:share_plus/share_plus.dart';

enum _ClanTab { guild, members, ranking, requests }

class AndroidClanDetailPage extends StatefulWidget {
  const AndroidClanDetailPage({
    super.key,
    required this.clanId,
    this.popOnExit = true,
    this.fromWorld = false,
  });

  final String clanId;
  final bool fromWorld;

  /// False when embedded in the clan hub, which swaps views on its own.
  final bool popOnExit;

  static Future<void> open(BuildContext context, String clanId) =>
      NChatRoutes.push(context, AndroidClanDetailPage(clanId: clanId));

  @override
  State<AndroidClanDetailPage> createState() => _AndroidClanDetailPageState();
}

class _AndroidClanDetailPageState extends State<AndroidClanDetailPage>
    with WidgetsBindingObserver {
  final _service = ClanService.instance;
  final _owner = ClanService.instance.uid;
  StreamSubscription<User?>? _auth;
  bool _ended = false;
  bool get _active =>
      mounted && !_ended && _owner != null && _service.uid == _owner;
  final _cards = RoomMembers(ChatService.instance.watchMemberCards);
  final _applicants = RoomMembers(ChatService.instance.watchMemberCards);
  bool _ticker = false;
  bool _foreground = true;
  bool get _visible => _ticker && _foreground;
  List<String> _memberIds = const [];
  List<String> _applicantIds = const [];
  late Stream<List<ClanJoinRequest>> _requests = _service.watchRequests(
    widget.clanId,
  );

  final _progress = ValueNotifier<Clan?>(null);
  final _roster = ValueNotifier<List<ClanMember>>(const []);
  late Stream<Clan?> _clanStream = _watchClan();
  late Stream<ClanMemberRole?> _roleStream = _watchRole();
  late Stream<bool> _requestStream = _service.watchMyRequest(widget.clanId);
  late Stream<UserLevel?> _meStream = _service.watchUserLevel(
    _service.uid ?? '',
  );

  ClanConfig _config = ClanService.instance.cachedConfig;
  _ClanTab? _selectedTab;
  final _scroll = NovaProfileScroll<_ClanTab>();
  bool _busy = false;
  bool _moderator = false;
  DateTime? _kickCooldown;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    if (_service.available) {
      _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
        if (!mounted ||
            _ended ||
            user?.uid == _owner && user?.isAnonymous == false)
          return;
        setState(() {
          _ended = true;
          _cards.sync(const [], active: false);
          _applicants.sync(const [], active: false);
        });
      });
    }
    _service.config().then((cfg) {
      if (mounted) setState(() => _config = cfg);
    });
    clanIsModerator().then((value) {
      if (mounted && value) setState(() => _moderator = true);
    });
    _service.kickCooldownUntil(widget.clanId).then((until) {
      if (mounted && until != null) setState(() => _kickCooldown = until);
    });
  }

  // XP can change with every message. Only identity and permission changes
  // need a new scaffold; the header and active tab observe their own data.
  Stream<Clan?> _watchClan() => _service
      .watchClan(widget.clanId)
      .map((clan) {
        if (mounted) _progress.value = clan;
        return clan;
      })
      .distinct(
        (previous, clan) =>
            previous != null &&
            clan != null &&
            previous.name == clan.name &&
            previous.privacy == clan.privacy &&
            previous.autoAccept == clan.autoAccept &&
            previous.leaderUid == clan.leaderUid &&
            previous.chatId == clan.chatId &&
            previous.memberCount == clan.memberCount &&
            _config.capacityFor(previous.totalXp) ==
                _config.capacityFor(clan.totalXp),
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _ticker) return;
    _ticker = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_active) _syncRoster();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (!_active || foreground == _foreground) return;
    _foreground = foreground;
    _syncRoster();
  }

  void _syncRoster() {
    _cards.sync(_memberIds, active: _visible);
    _applicants.sync(_applicantIds, active: _visible && _applicantIds.isNotEmpty);
  }

  Stream<ClanMemberRole?> _watchRole() =>
      _service.watchMembers(widget.clanId).map((members) {
        if (!_active) return null;
        _roster.value = members;
        _memberIds = members.map((member) => member.uid).toList()..sort();
        _syncRoster();
        for (final member in members) {
          if (member.uid == _me) return member.role;
        }
        return null;
      }).distinct();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_auth?.cancel());
    _cards.dispose();
    _applicants.dispose();
    _progress.dispose();
    _roster.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _me => _service.uid ?? '';

  Widget _directory(RoomMembers cards, Widget Function() build) =>
      ListenableBuilder(listenable: cards.directory, builder: (_, _) => build());

  String _nameOf(String uid, [Map<String, String>? fallback]) {
    final card = _cards[uid] ?? _applicants[uid] ?? fallback;
    final nick = card?['nickname'] ?? '';
    if (nick.isNotEmpty) return nick;
    final user = card?['username'] ?? '';
    return user.isNotEmpty ? '@$user' : uid;
  }

  /// For an action a visible button on this page shows its own `loading:`
  /// for — the button and `_busy` are the only ones tied together, so no
  /// other button on the page lights up.
  Future<void> _run(Future<void> Function() action, {String? success}) async {
    if (!_active || _busy) return;
    setState(() => _busy = true);
    final loc = AppLocalizations.of(context);
    try {
      await action();
      if (success != null && _active) AppNotification.success(success);
    } catch (err) {
      if (_active) clanShowError(loc, err);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// For an action with no single button to show loading on — menu items,
  /// sheet options. Feedback comes from the global top bar instead, so it
  /// never gets misattributed to an unrelated button like Leave.
  Future<bool> _runGlobal(
    Future<void> Function() action, {
    String? success,
  }) async {
    if (!_active || _running) return false;
    final loc = AppLocalizations.of(context);
    _running = true;
    try {
      await GlobalBusy.run(loc.notificationProcessing, action);
      if (success != null && _active) AppNotification.success(success);
      return _active;
    } catch (err) {
      if (_active) clanShowError(loc, err);
      return false;
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    if (!_active) {
      return Scaffold(
        backgroundColor: palette.background,
        appBar: FluentAppBar(title: loc.ncClan),
        body: AndroidEmptyClan(message: loc.clanErrLoginRequired),
      );
    }
    return StreamBuilder<Clan?>(
      stream: _clanStream,
      builder: (context, clanSnap) {
        final clan = clanSnap.data;
        if (clan == null) {
          return Scaffold(
            backgroundColor: palette.background,
            appBar: FluentAppBar(title: loc.ncClan),
            body: clanSnap.hasError
                ? ClanRetry(
                    onRetry: () => setState(() => _clanStream = _watchClan()),
                  )
                : clanSnap.connectionState == ConnectionState.waiting
                ? const Center(child: AppLoading())
                : AndroidEmptyClan(message: loc.clanErrClanGone),
          );
        }
        return StreamBuilder<ClanMemberRole?>(
          stream: _roleStream,
          builder: (context, memberSnap) {
            final perms = ClanPermissions(memberSnap.data);
            return Scaffold(
              backgroundColor: palette.background,
              appBar: memberSnap.hasError ||
                      memberSnap.connectionState == ConnectionState.waiting
                  ? FluentAppBar(title: clan.name)
                  : null,
              body: memberSnap.hasError
                  ? ClanRetry(
                      onRetry: () => setState(() => _roleStream = _watchRole()),
                    )
                  : memberSnap.connectionState == ConnectionState.waiting
                  ? const Center(child: AppLoading())
                  : LayoutBuilder(
                      builder: (context, box) => _body(
                        loc,
                        clan,
                        perms,
                        NovaProfileMetrics.inset(context, box.maxWidth),
                      ),
                    ),
            );
          },
        );
      },
    );
  }

  Widget _body(
    AppLocalizations loc,
    Clan clan,
    ClanPermissions perms,
    double inset,
  ) {
    final tabs = [
      if (perms.isMember) _ClanTab.guild,
      _ClanTab.members,
      _ClanTab.ranking,
      if (perms.canReviewRequests && clan.privacy == ClanPrivacy.public)
        _ClanTab.requests,
    ];
    final tab = tabs.contains(_selectedTab) ? _selectedTab! : tabs.first;
    if (tab != _ClanTab.requests && _applicantIds.isNotEmpty) {
      _applicantIds = const [];
      _applicants.sync(_applicantIds, active: false);
    }
    final toolbar = NovaProfileMetrics.toolbar(context);
    final strip = Material(
      color: context.appColors.background,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset, vertical: AppSpacing.md),
        child: FluentSegmented<_ClanTab>(
                  values: tabs,
                  selected: tab,
                  margin: EdgeInsets.zero,
                  pill: true,
                  labelOf: (t) => switch (t) {
                    _ClanTab.guild => 'Guild',
                    _ClanTab.members => loc.clanTabMembers,
                    _ClanTab.ranking => loc.clanTabRanking,
                    _ClanTab.requests => loc.clanTabRequests,
                  },
          onChanged: (t) {
            if (t == tab) return;
            _scroll.switchTo(tab, t);
            setState(() => _selectedTab = t);
          },
        ),
      ),
    );
    return _scroll.track(CustomScrollView(
      controller: _scroll,
      slivers: [
        NovaCollapsibleAppBar(
          title: clan.name,
          expandedTitle: loc.ncClanInfo,
          actions: [
            AppIconButton(
              icon: AppIcons.ranking,
              tooltip: loc.ncLeaderboard,
              onPressed: () => AndroidClanLeaderboardPage.open(context),
            ),
            NChatOverflowMenuButton(
              size: AppSpacing.touchTarget,
              entriesBuilder: () => _clanMenuEntries(clan, perms, _roster.value),
            ),
          ],
        ),
        SliverToBoxAdapter(
          child: ValueListenableBuilder<Clan?>(
            valueListenable: _progress,
            builder: (context, current, _) =>
                ClanHeaderCard(clan: current ?? clan, config: _config, online: _cards.online),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(inset, AppSpacing.md, inset, 0),
            child: perms.isMember
                ? _memberActions(loc, clan)
                : _visitorActions(loc, clan),
          ),
        ),
        SliverLayoutBuilder(
          builder: (context, geometry) {
            _scroll.pinnedOffset = geometry.precedingScrollExtent - toolbar;
            return PinnedHeaderSliver(child: strip);
          },
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            inset,
            0,
            inset,
            MediaQuery.paddingOf(context).bottom + AppSpacing.xxxl,
          ),
          sliver: switch (tab) {
            _ClanTab.guild => SliverToBoxAdapter(
              child: ValueListenableBuilder<Clan?>(
                valueListenable: _progress,
                builder: (context, current, _) => ClanGuild(
                  key: ValueKey((clan.id, _service.uid)),
                  clan: current ?? clan,
                  permissions: perms,
                  fromWorld: widget.fromWorld,
                ),
              ),
            ),
            _ClanTab.requests => SliverToBoxAdapter(
              child: _requestsList(loc, clan),
            ),
            _ => ValueListenableBuilder<List<ClanMember>>(
              valueListenable: _roster,
              builder: (context, members, _) => _directory(_cards, () {
                final rows = tab == _ClanTab.ranking ? members : [...members];
                if (tab == _ClanTab.members) {
                  final names = {
                    for (final member in members) member.uid: _nameOf(member.uid).toLowerCase(),
                  };
                  rows.sort((a, b) {
                    final rank = b.role.rank.compareTo(a.role.rank);
                    return rank == 0 ? names[a.uid]!.compareTo(names[b.uid]!) : rank;
                  });
                }
                return SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final member = rows[index];
                    return Material(
                      key: ValueKey(member.uid),
                      color: context.appColors.layer,
                      borderRadius: BorderRadius.vertical(
                        top: index == 0
                            ? const Radius.circular(AppRadius.lg)
                            : Radius.zero,
                        bottom: index == rows.length - 1
                            ? const Radius.circular(AppRadius.lg)
                            : Radius.zero,
                      ),
                      child: _memberTile(
                        loc,
                        clan,
                        perms,
                        member,
                        tab == _ClanTab.ranking ? index + 1 : null,
                      ),
                    );
                  },
                );
              }),
            ),
          },
        ),
      ],
    ));
  }

  Widget _memberActions(AppLocalizations loc, Clan clan) {
    final id = loc.localeName.startsWith('id');
    if (clan.chatId.isEmpty)
      return _note(AppIcons.messageMultiple01, loc.clanErrGeneric);
    return Row(
      children: [
        Expanded(
          child: AppButton.primary(
            label: loc.clanOpenChat,
            icon: AppIcons.messageMultiple01,
            expand: true,
            onPressed: () => _openChat(clan),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppIconButton(
          icon: AppIcons.megaphone01,
          tooltip: id ? 'Pengumuman dan acara' : 'Announcements and events',
          tonal: true,
          size: 48,
          onPressed: () => _openBoard(clan),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppIconButton(
          icon: AppIcons.workHistory,
          tooltip: id ? 'Riwayat aktivitas klan' : 'Clan activity',
          tonal: true,
          size: 48,
          onPressed: () =>
              NChatRoutes.push(context, SpaceActivityPage(roomId: clan.chatId)),
        ),
      ],
    );
  }

  Future<void> _openBoard(Clan clan) async {
    final loc = AppLocalizations.of(context);
    await _runGlobal(() async {
      final room = await ChatService.instance.getConversation(clan.chatId);
      if (!mounted) return;
      if (room == null ||
          room.clanId != clan.id ||
          !room.participants.contains(_me)) {
        AppNotification.error(loc.clanErrGeneric);
        return;
      }
      unawaited(NChatRoutes.push<void>(context, SpaceBoardPage(room: room)));
    });
  }

  Widget _note(Object icon, String text) {
    return AppSurface(
      radius: AppRadius.md,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          AppIcon(
            icon,
            size: AppIconSize.inline,
            color: context.appColors.textSub,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text, style: context.appColors.typography.bodySub),
          ),
        ],
      ),
    );
  }

  Widget _visitorActions(AppLocalizations loc, Clan clan) {
    return StreamBuilder<UserLevel?>(
      stream: _meStream,
      builder: (context, meSnap) {
        if (meSnap.hasError)
          return ClanRetry(
            onRetry: () =>
                setState(() => _meStream = _service.watchUserLevel(_me)),
          );
        if (meSnap.connectionState == ConnectionState.waiting)
          return const Center(child: AppLoading());
        final me = meSnap.data;
        if (me?.clanId != null && me!.clanId != clan.id) {
          return _note(AppIcons.userGroup, loc.clanInClanNote);
        }
        if (_kickCooldown?.isAfter(DateTime.now()) ?? false) {
          return _note(
            AppIcons.clock01,
            loc.clanCooldownKick(clanFormatDate(context, _kickCooldown!)),
          );
        }
        switch (clan.privacy) {
          case ClanPrivacy.invite:
            return _note(clanPrivacyIcon(clan.privacy), loc.clanInviteOnlyNote);
          case ClanPrivacy.closed:
            return _note(clanPrivacyIcon(clan.privacy), loc.clanClosedNote);
          case ClanPrivacy.public:
            break;
        }
        return StreamBuilder<bool>(
          stream: _requestStream,
          builder: (context, reqSnap) {
            if (reqSnap.hasError)
              return ClanRetry(
                onRetry: () => setState(
                  () => _requestStream = _service.watchMyRequest(clan.id),
                ),
              );
            if (reqSnap.connectionState == ConnectionState.waiting)
              return const Center(child: AppLoading());
            final pending = reqSnap.data ?? false;
            if (pending) {
              return AppButton.secondary(
                label: loc.clanCancelRequest,
                icon: AppIcons.cancel01,
                expand: true,
                loading: _busy,
                onPressed: () => _run(() => _service.cancelRequest(clan.id)),
              );
            }
            if (clan.memberCount >= _config.capacityFor(clan.totalXp)) {
              return _note(AppIcons.userBlock01, loc.clanFullNote);
            }
            return AppButton.primary(
              label: clan.autoAccept ? loc.ncJoinClan : loc.clanRequestJoin,
              icon: AppIcons.userAdd01,
              expand: true,
              loading: _busy,
              onPressed: () => _join(clan),
            );
          },
        );
      },
    );
  }

  Future<void> _join(Clan clan) async {
    final loc = AppLocalizations.of(context);
    await _run(() async {
      final status = await _service.join(clan.id);
      AppNotification.success(
        status == 'joined' ? loc.clanJoined : loc.clanRequestSent,
      );
    });
  }

  Widget _group(List<Widget> rows) {
    return AppSurface(
      radius: AppRadius.lg,
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 70,
                color: context.appColors.stroke,
              ),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _memberTile(
    AppLocalizations loc,
    Clan clan,
    ClanPermissions perms,
    ClanMember member,
    int? rank,
  ) {
    final card = _cards[member.uid] ?? const <String, String>{};
    final username = card['username'] ?? '';
    final name = _nameOf(member.uid);
    return InkWell(
      onTap: () => _memberSheet(clan, perms, member),
      child: MemberIdentity.row(
        uid: member.uid,
        name: name,
        avatar: FluentAvatar(
          avatar: card['avatar'] ?? '',
          name: name,
          userId: member.uid,
          inChat: true,
          size: AppSpacing.buttonHeight,
          decorationId: card['decoration'] ?? '',
          frameId: card['frame'] ?? '',
        ),
        verified: card['verified'] == 'true',
        clanTag: clan.tag,
        rank: rank,
        level: int.tryParse(card['level'] ?? '') ?? 0,
        subtitle: rank != null || username.isEmpty
            ? loc.clanContribution(member.xp)
            : '@$username',
        role: rank == null ? ClanRolePill(role: member.role) : null,
      ),
    );
  }

  Widget _requestsList(AppLocalizations loc, Clan clan) {
    return StreamBuilder<List<ClanJoinRequest>>(
      stream: _requests,
      builder: (context, snap) {
        if (snap.hasError)
          return ClanRetry(
            onRetry: () =>
                setState(() => _requests = _service.watchRequests(clan.id)),
          );
        final requests = snap.data ?? const <ClanJoinRequest>[];
        if (snap.connectionState == ConnectionState.waiting)
          return const Center(child: AppLoading());
        if (requests.isEmpty) {
          _applicantIds = const [];
          _applicants.sync(_applicantIds, active: false);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Center(
              child: Text(
                loc.clanNoRequests,
                style: context.appColors.typography.bodySub,
              ),
            ),
          );
        }
        _applicantIds = requests.map((r) => r.uid).toList()..sort();
        _applicants.sync(_applicantIds, active: _visible);
        return _directory(_applicants, () => _group([
          for (final req in requests)
            FluentTile(
              leading: FluentAvatar(
                avatar: _applicants[req.uid]?['avatar'] ?? '',
                name: _nameOf(req.uid),
                userId: req.uid,
                inChat: true,
                size: 40,
              ),
              title: _nameOf(req.uid),
              titleBuilder: (title) => NovaIdentityName(
                uid: req.uid,
                verified: _applicants[req.uid]?['verified'] == 'true',
                clanTag: _applicants[req.uid]?['clanTag'] ?? '',
                child: NovaNameplate(uid: req.uid, child: title),
              ),
              description: req.createdAt == null
                  ? null
                  : clanFormatDate(context, req.createdAt!),
              onTap: () => AndroidUserProfileSheet.show(
                context,
                peerUid: req.uid,
                peerInfo: _applicants[req.uid] ?? {'uid': req.uid},
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    icon: AppIcons.cancel01,
                    tooltip: loc.clanReject,
                    size: 48,
                    iconSize: AppIconSize.inline,
                    onPressed: () => _runGlobal(
                      () => _service.respondRequest(clan.id, req.uid, false),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: AppIcons.checkmarkCircle02,
                    tooltip: loc.clanAccept,
                    filled: true,
                    size: 48,
                    iconSize: AppIconSize.inline,
                    onPressed: () => _runGlobal(
                      () => _service.respondRequest(clan.id, req.uid, true),
                      success: loc.clanMemberAdded(_nameOf(req.uid)),
                    ),
                  ),
                ],
              ),
            ),
        ]));
      },
    );
  }

  void _openChat(Clan clan) {
    NChatRoutes.push(
      context,
      AndroidChatRoomPage(
        conversationId: clan.chatId,
        peerInfo: const {},
        kind: NChatKind.group,
      ),
    );
  }

  Future<void> _memberSheet(
    Clan clan,
    ClanPermissions perms,
    ClanMember member,
  ) async {
    final loc = AppLocalizations.of(context);
    final self = member.uid == _me;
    final name = _nameOf(member.uid);
    final action = await AppBottomSheet.show<String>(
      context,
      title: name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              children: [
                ClanRolePill(role: member.role),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  loc.clanContribution(member.xp),
                  style: AppTypography.caption,
                ),
              ],
            ),
          ),
          AppSheetOption(
            label: loc.clanViewProfile,
            icon: AppIcons.userCircle,
            selected: false,
            onTap: () => Navigator.of(context).pop('profile'),
          ),
          if (!self)
            for (final next in ClanMemberRole.values)
              if (perms.canAssign(member.role, next))
                AppSheetOption(
                  label:
                      '${loc.localeName.startsWith('id') ? 'Jadikan' : 'Set as'} ${clanRoleLabel(loc, next)}',
                  icon: clanRoleIcon(next),
                  selected: false,
                  onTap: () => Navigator.of(context).pop(next.name),
                ),
          if (!self && perms.canTransfer)
            AppSheetOption(
              label: loc.clanTransfer,
              icon: AppIcons.crown,
              selected: false,
              onTap: () => Navigator.of(context).pop('transfer'),
            ),
          if (!self && perms.canKick(member.role))
            AppSheetOption(
              label: loc.clanKick,
              icon: AppIcons.userRemove01,
              selected: false,
              onTap: () => Navigator.of(context).pop('kick'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    final next = ClanMemberRole.tryParse(action);
    if (next != null && perms.canAssign(member.role, next)) {
      await _runGlobal(
        () => _service.setRole(clan.id, member.uid, next),
        success: loc.clanSaved,
      );
      return;
    }
    switch (action) {
      case 'profile':
        AndroidUserProfileSheet.show(
          context,
          peerUid: member.uid,
          peerInfo: _cards[member.uid] ?? {'uid': member.uid},
        );
      case 'transfer':
        final ok = await AppDialog.confirm(
          context,
          title: loc.clanTransfer,
          body: loc.clanTransferConfirm(name),
          confirmLabel: loc.clanTransfer,
          danger: true,
        );
        if (ok) await _runGlobal(() => _service.transfer(clan.id, member.uid));
      case 'kick':
        final ok = await AppDialog.confirm(
          context,
          title: loc.clanKick,
          body: loc.clanKickConfirm(name, _config.kickCooldownHours),
          confirmLabel: loc.clanKick,
          danger: true,
        );
        if (!ok || !mounted) return;
        final reason = await roomModerationReason(context);
        if (reason == null || !mounted || _ended) return;
        await _runGlobal(() => _service.kick(clan.id, member.uid, reason));
    }
  }

  Future<void> _leave(ClanPermissions perms, List<ClanMember> members) async {
    final loc = AppLocalizations.of(context);
    if (_busy) return;
    if (!perms.isLeader) {
      final ok = await AppDialog.confirm(
        context,
        title: loc.ncLeaveClan,
        body: loc.clanLeaveConfirm,
        confirmLabel: loc.ncLeaveClan,
        danger: true,
      );
      if (ok) await _doLeave(false);
      return;
    }
    final successor = ClanMember.successor(members);
    if (successor != null) {
      final successorCard = _cards[successor.uid] ??
          await ChatService.instance.peerInfo(successor.uid);
      if (!_active) return;
      final ok = await AppDialog.confirm(
        context,
        title: loc.ncLeaveClan,
        body: loc.clanLeaveHandover(_nameOf(successor.uid, successorCard)),
        confirmLabel: loc.ncLeaveClan,
        danger: true,
      );
      if (ok) await _doLeave(false);
      return;
    }
    await _confirmDisbandLeave();
  }

  Future<void> _confirmDisbandLeave() async {
    final loc = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      title: loc.clanDisband,
      body:
          '${loc.clanLeaveDisbandConfirm}\n\n'
          '${loc.clanDisbandConfirm(_config.disbandCooldownHours)}',
      confirmLabel: loc.clanLeaveAndDisband,
      danger: true,
    );
    if (ok) await _doLeave(true);
  }

  Future<void> _doLeave(bool confirmDisband) async {
    if (!_active || _busy) return;
    final loc = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final result = await _service.leave(
        clanId: widget.clanId,
        confirmDisband: confirmDisband,
      );
      AppNotification.success(
        result.status == 'disbanded' ? loc.clanDisbanded : loc.clanLeft,
      );
      if (mounted && widget.popOnExit) Navigator.of(context).maybePop();
    } catch (err) {
      if (ClanService.reasonOf(err) == 'leader_must_confirm_disband') {
        if (mounted) setState(() => _busy = false);
        if (mounted) await _confirmDisbandLeave();
        return;
      }
      clanShowError(loc, err);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<NChatMenuEntry> _clanMenuEntries(
    Clan clan,
    ClanPermissions perms,
    List<ClanMember> members,
  ) {
    final loc = AppLocalizations.of(context);
    final entries = <NChatMenuEntry>[
      if (perms.canInvite && clan.privacy != ClanPrivacy.closed)
        NChatMenuEntry(
          icon: AppIcons.link01,
          label: loc.clanInvite,
          onTap: () => _inviteSheet(clan),
        ),
      if (perms.canAddMembers)
        NChatMenuEntry(
          icon: AppIcons.userAdd01,
          label: loc.clanAddMember,
          onTap: () => _addMemberSheet(clan),
        ),
      if (perms.canEditInfo)
        NChatMenuEntry(
          icon: AppIcons.settings02,
          label: loc.clanSettings,
          onTap: () => NChatRoutes.push(
            context,
            AndroidClanSettingsPage(clanId: clan.id),
          ),
        ),
    ];
    entries.add(
      NChatMenuEntry(
        icon: AppIcons.flag02,
        label: loc.clanReport,
        dividerAbove: entries.isNotEmpty,
        onTap: () => _reportSheet(clan),
      ),
    );
    if (perms.isMember) {
      entries.add(
        NChatMenuEntry(
          icon: AppIcons.logout03,
          label: loc.ncLeaveClan,
          destructive: true,
          onTap: () => _leave(perms, members),
        ),
      );
    }
    if (_moderator && clan.leaderUid != _me) {
      entries.add(
        NChatMenuEntry(
          icon: AppIcons.shieldUser,
          label: loc.clanModDisband,
          destructive: true,
          dividerAbove: true,
          onTap: () => _moderateDisband(clan),
        ),
      );
    }
    return entries;
  }

  Future<void> _inviteSheet(Clan clan) async {
    final loc = AppLocalizations.of(context);
    ClanInvite? invite;
    await _runGlobal(() async {
      invite = await _service.createInvite(clan.id);
    });
    if (!_active || invite == null) return;
    final link = invite!.link;
    final days = (_config.inviteTtlHours / 24).ceil();
    await AppBottomSheet.show<void>(
      context,
      title: loc.clanInviteTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(loc.clanInviteBody(days), style: AppTypography.bodySub),
          const SizedBox(height: AppSpacing.md),
          AppSurface(
            radius: AppRadius.md,
            padding: const EdgeInsets.all(AppSpacing.md),
            child: SelectableText(link, style: AppTypography.bodyStrong),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: AppButton.secondary(
                  label: loc.clanInviteCopy,
                  icon: AppIcons.copy01,
                  expand: true,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: link));
                    AppNotification.success(loc.clanInviteCopied);
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton.primary(
                  label: loc.clanInviteShare,
                  icon: AppIcons.share01,
                  expand: true,
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(text: loc.clanInviteShareText(clan.name, link)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.subtleDanger(
            label: loc.clanInviteRevoke,
            icon: AppIcons.delete02,
            expand: true,
            onPressed: () async {
              Navigator.of(context).pop();
              await _runGlobal(
                () => _service.revokeInvites(clan.id),
                success: loc.clanInviteRevoked,
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _addMemberSheet(Clan clan) async {
    final loc = AppLocalizations.of(context);
    final picked = await AppBottomSheet.show<Map<String, String>>(
      context,
      title: loc.clanAddMember,
      scrollable: false,
      heightFactor: 0.8,
      child: const _UserPicker(),
    );
    if (!mounted || picked == null) return;
    final uid = picked['uid'] ?? '';
    if (uid.isEmpty) return;
    final name = (picked['nickname'] ?? '').isNotEmpty
        ? picked['nickname']!
        : uid;
    await _runGlobal(
      () => _service.addMember(clan.id, uid),
      success: loc.clanMemberAdded(name),
    );
  }

  Future<void> _moderateDisband(Clan clan) async {
    final loc = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      title: loc.clanModDisband,
      body: loc.clanModDisbandConfirm,
      confirmLabel: loc.clanDisband,
      danger: true,
    );
    if (!ok || !mounted) return;
    final reason = await roomModerationReason(context, required: true);
    if (reason == null || !mounted || _ended) return;
    final disbanded = await _runGlobal(
      () => _service.disband(clan.id, reason: reason),
      success: loc.clanDisbanded,
    );
    if (disbanded && mounted && widget.popOnExit)
      Navigator.of(context).maybePop();
  }

  Future<void> _reportSheet(Clan clan) async {
    final loc = AppLocalizations.of(context);
    final reasons = {
      'offensive_name': loc.clanReportReasonName,
      'offensive_image': loc.clanReportReasonImage,
      'offensive_description': loc.clanReportReasonDescription,
      'other': loc.clanReportReasonOther,
    };
    final reason = await AppBottomSheet.show<String>(
      context,
      title: loc.clanReport,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in reasons.entries)
            AppSheetOption(
              label: entry.value,
              selected: false,
              onTap: () => Navigator.of(context).pop(entry.key),
            ),
        ],
      ),
    );
    if (reason == null) return;
    final sent = await GlobalBusy.run(
      loc.notificationProcessing,
      () => _service.reportClan(clan.id, reason),
    );
    if (!mounted) return;
    if (sent) {
      AppNotification.success(loc.clanReportSent);
    } else {
      AppNotification.error(loc.clanErrGeneric);
    }
  }
}

class _UserPicker extends StatefulWidget {
  const _UserPicker();

  @override
  State<_UserPicker> createState() => _UserPickerState();
}

class _UserPickerState extends State<_UserPicker> {
  List<Map<String, String>> _results = const [];
  final _searchText = TextEditingController();

  @override
  void dispose() {
    _searchText.dispose();
    super.dispose();
  }
  bool _loading = false;
  int _generation = 0;

  Future<void> _search(String query) async {
    final generation = ++_generation;
    if (query.trim().isEmpty) {
      setState(() {
        _results = const [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    final results = await ChatService.instance.searchUsers(query);
    if (!mounted || generation != _generation || _searchText.text != query) return;
    setState(() {
      _results = results;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          hint: loc.clanAddMemberHint,
          controller: _searchText,
          autofocus: true,
          margin: EdgeInsets.zero,
          onChanged: _search,
        ),
        const SizedBox(height: AppSpacing.md),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _results.length,
            itemBuilder: (context, index) {
              final user = _results[index];
              final clanTag = user['clanTag'] ?? '';
              final nick = user['nickname'] ?? '';
              final username = user['username'] ?? '';
              return FluentTile(
                leading: FluentAvatar(
                  avatar: user['avatar'] ?? '',
                  name: nick.isNotEmpty ? nick : username,
                  userId: user['uid'],
                  inChat: true,
                  size: 40,
                ),
                title: nick.isNotEmpty ? nick : '@$username',
                titleBuilder: (title) => NovaIdentityName(
                  uid: user['uid'],
                  verified: user['verified'] == 'true',
                  child: NovaNameplate(uid: user['uid'], child: title),
                ),
                description: username.isNotEmpty ? '@$username' : null,
                enabled: clanTag.isEmpty,
                trailing: clanTag.isEmpty
                    ? AppIcon(
                        AppIcons.userAdd01,
                        size: AppIconSize.md,
                        color: context.appColors.accent,
                      )
                    : NChatClanTag(tag: clanTag),
                onTap: () => Navigator.of(context).pop(user),
              );
            },
          ),
        ),
      ],
    );
  }
}

class AndroidEmptyClan extends StatelessWidget {
  const AndroidEmptyClan({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              AppIcons.userGroup,
              size: AppIconSize.md,
              color: palette.textSub,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: palette.typography.bodySub,
            ),
          ],
        ),
      ),
    );
  }
}
