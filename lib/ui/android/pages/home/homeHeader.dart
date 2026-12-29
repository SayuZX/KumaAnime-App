part of 'androidHomePage.dart';

class _Greeting extends StatelessWidget {
  const _Greeting({required this.onSettings, required this.onUpdates});
  final VoidCallback onSettings;
  final VoidCallback onUpdates;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final social = SocialService.instance;
    final hour = DateTime.now().hour;
    final greeting = hour < 5 || hour >= 18
        ? loc.homeEvening
        : hour < 12
        ? loc.homeMorning
        : loc.homeAfternoon;
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<UserProfile>(
            valueListenable: social.profileNotifier,
            builder: (context, profile, _) {
              final name = profile.resolvedName.trim();
              final title = name.isEmpty ? loc.accountGuest : name;
              return Tooltip(
                message: loc.accountTitle,
                child: AppPressable(
                  transparentSurface: true,
                  onTap: () =>
                      AndroidRoutes.push(context, const AndroidAccountPage()),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: FluentAvatar(
                            avatar: profile.avatar.isNotEmpty
                                ? profile.avatar
                                : social.avatar,
                            name: title,
                            size: 36,
                            userId: social.uid,
                            decorationId: profile.avatarDecorationId,
                            frameId: profile.avatarFrameId,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              greeting,
                              style: context.appColors.typography.caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              title,
                              style: context.appColors.typography.subtitle
                                  .copyWith(fontWeight: FontWeight.w700),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        ValueListenableBuilder<UpdateCheckResult?>(
          valueListenable: availableUpdate,
          builder: (context, update, _) => ValueListenableBuilder<FriendEntry?>(
            valueListenable: FriendRequestListener.latest,
            builder: (context, request, child) => Badge(
              isLabelVisible: update != null || request != null,
              backgroundColor: context.appColors.accent,
              alignment: const Alignment(.48, -.5),
              child: child,
            ),
            child: AppIconButton(
              icon: AppIcons.notification03,
              tooltip: update == null
                  ? loc.ntfNotifications
                  : loc.updAvailableBadge,
              onPressed: () => AppBottomSheet.show<void>(
                context,
                title: loc.ntfNotifications,
                child: _Notifications(onUpdates: onUpdates),
              ),
            ),
          ),
        ),
        AppIconButton(
          icon: AppIcons.settings01,
          tooltip: loc.settingsTitle,
          onPressed: onSettings,
        ),
      ],
    );
  }
}

class _Notifications extends StatefulWidget {
  const _Notifications({required this.onUpdates});
  final VoidCallback onUpdates;
  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  bool _checkingUpdate = false;
  Future<void> _onUpdatePressed() async {
    final loc = AppLocalizations.of(context);
    final pending = availableUpdate.value;
    if (pending != null) {
      showUpdateSheet(
        context,
        pending.description,
        pending.downloadLink,
        pending.preRelease,
        pending.latestVersion,
        forceTrigger: true,
      );
      return;
    }
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    AppNotification.info(loc.updChecking);
    UpdateCheckResult? result;
    var failed = false;
    try {
      result = await checkForUpdates();
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (failed) {
      AppNotification.error(loc.updCheckFailed);
      return;
    }
    if (result == null) {
      AppNotification.success(loc.updUpToDate(AppVersion.instance.version));
      return;
    }
    showUpdateSheet(
      context,
      result.description,
      result.downloadLink,
      result.preRelease,
      result.latestVersion,
      forceTrigger: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final nav = Navigator.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<UpdateCheckResult?>(
          valueListenable: availableUpdate,
          builder: (context, update, _) => FluentTile(
            icon: AppIcons.download01,
            title: _checkingUpdate
                ? loc.updChecking
                : update == null
                ? loc.updCheckTooltip
                : loc.updAvailableBadge,
            description: update?.latestVersion,
            trailing: _checkingUpdate ? const AppLoading(size: 20) : null,
            onTap: _checkingUpdate ? null : _onUpdatePressed,
          ),
        ),
        ValueListenableBuilder<FriendEntry?>(
          valueListenable: FriendRequestListener.latest,
          builder: (context, sender, _) {
            if (sender == null) return const SizedBox.shrink();
            return NovaNameplate(
              uid: sender.uid,
              child: FluentTile(
                leading: FluentAvatar(
                  avatar: sender.avatar,
                  name: sender.nickname,
                  userId: sender.uid,
                  size: 40,
                ),
                title: '${loc.friendsTitle} · ${loc.friendsRequestsTab}',
                description: sender.nickname,
                onTap: () {
                  nav.pop();
                  nav.push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const AndroidFriendsPage(showRequests: true),
                    ),
                  );
                },
              ),
            );
          },
        ),
        FluentNavTile(
          icon: AppIcons.clock01,
          title: loc.tabTerbaruEpisodes,
          onTap: () {
            nav.pop();
            widget.onUpdates();
          },
        ),
        FluentNavTile(
          icon: AppIcons.news01,
          title: loc.ntfAnimeNews,
          onTap: () {
            nav.pop();
            AndroidRoutes.push(context, const AndroidNewsPage());
          },
        ),
        FluentNavTile(
          icon: AppIcons.settings01,
          title: loc.settingsTitle,
          description: loc.settingsNotificationsDesc,
          onTap: () {
            nav.pop();
            AndroidRoutes.push(context, const AndroidNotificationsPage());
          },
        ),
      ],
    );
  }
}

class _HomeSearch extends StatelessWidget {
  const _HomeSearch({required this.legacy});
  final bool legacy;

  Future<void> _explore(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final profile = SocialService.instance.profileNotifier.value;
    const roles = {'founder', 'owner', 'administrator', 'developer', 'admin'};
    final privileged =
        roles.contains(profile.role.trim().toLowerCase()) ||
        profile.permissions.any((p) => roles.contains(p.trim().toLowerCase()));
    void open(Widget page) => AndroidRoutes.push(context, page);
    final routes = <(Object, String, VoidCallback)>[
      (
        AppIcons.search01,
        loc.nvSearch,
        () => open(const NovaContentPage(autofocus: true)),
      ),
      (
        AppIcons.film01,
        loc.cbMovies,
        () => open(const NovaContentPage(kind: 'movie')),
      ),
      (
        AppIcons.tv01,
        loc.nvSeries,
        () => open(const NovaContentPage(kind: 'series')),
      ),
      (
        AppIcons.calendar03,
        loc.nvAiring,
        () => open(const NovaContentPage(kind: 'anime', sort: 'schedule')),
      ),
      (
        AppIcons.bookmark01,
        loc.nvComics,
        () => open(const NovaContentPage(kind: 'manga')),
      ),
      (
        AppIcons.layers01,
        loc.nvWebcomics,
        () => open(const NovaContentPage(kind: 'comic')),
      ),
      if (SocialService.instance.memberUid case final uid? when privileged)
        (
          AppIcons.dashboardSquare01,
          loc.nvAdmin,
          () async {
            try {
              final rights = await ContentRepository.instance.command(
                'admin.access',
                {'account': uid},
              );
              if (!context.mounted || SocialService.instance.memberUid != uid)
                return;
              if (rights['canManage'] == true) {
                open(const NovaContentAdminPage());
              } else {
                AppNotification.error(loc.reqDenied);
              }
            } on ContentFailure catch (error) {
              if (context.mounted)
                AppNotification.error(
                  error.code == 'permission-denied'
                      ? loc.reqDenied
                      : loc.caFailed,
                );
            }
          },
        ),
    ];
    final destination = await AppBottomSheet.show<VoidCallback>(
      context,
      title: loc.cbDiscover,
      child: Builder(
        builder: (sheet) => AppCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (icon, label, action) in routes)
                ListTile(
                  leading: AppIcon(icon, color: sheet.appColors.accent),
                  title: Text(label, style: sheet.appColors.typography.body),
                  trailing: AppIcon(
                    Directionality.of(sheet) == TextDirection.rtl
                        ? NovaIcons.chevronLeft
                        : NovaIcons.chevronRight,
                    color: sheet.appColors.textSub,
                    size: AppIconSize.sm,
                  ),
                  onTap: () => Navigator.pop(sheet, action),
                ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted) destination?.call();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final search = HeroMode(
      enabled: !AppAnimations.disabled(context),
      child: Hero(
        tag: 'nova-search',
        transitionOnUserGestures: true,
        child: AppPressable(
          color: context.appColors.layerAlt,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
          onTap: () => AndroidRoutes.push(
            context,
            legacy ? const Search() : const AndroidSearchPage(),
          ),
          semanticsLabel: loc.searchTitle,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              AppIcon(
                AppIcons.search01,
                size: AppIconSize.md,
                color: context.appColors.textSub,
              ),
              const SizedBox(width: AppSpacing.itemLoose),
              Expanded(
                child: Text(
                  MediaQuery.textScalerOf(context).scale(16) > 22
                      ? loc.searchTitle
                      : loc.homeSearchHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appColors.typography.body.copyWith(
                    color: context.appColors.textSub,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Row(
      children: [
        Expanded(child: search),
        const SizedBox(width: AppSpacing.sm),
        AppIconButton(
          icon: AppIcons.layers01,
          tooltip: loc.cbDiscover,
          tonal: true,
          onPressed: () => _explore(context),
        ),
      ],
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts({
    required this.gutter,
    required this.legacy,
    required this.onMusic,
    required this.onUpdates,
  });
  final double gutter;
  final bool legacy;
  final VoidCallback onMusic;
  final VoidCallback onUpdates;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final disabled =
        !legacy &&
        context.select<MainNavProvider, bool>((p) => p.usingFallbackSource);
    void open(Widget page) => AndroidRoutes.push(context, page);
    final items = <(Object, String, VoidCallback?)>[
      (AppIcons.film01, loc.filmTitle, () => open(const AndroidFilmPage())),
      (
        AppIcons.grid,
        loc.discoverGenres,
        () => open(
          ChangeNotifierProvider<MainNavProvider>.value(
            value: context.read<MainNavProvider>(),
            child: legacy ? const GenresPage() : const AndroidGenresPage(),
          ),
        ),
      ),
      (NovaIcons.music, loc.navMusic, onMusic),
      (AppIcons.news01, loc.discoverNews, () => open(const AndroidNewsPage())),
      (
        AppIcons.subtitle,
        loc.subIndo,
        disabled
            ? null
            : () => open(
                legacy ? SubIndoPage() : AndroidLangSourcePage.indo(loc),
              ),
      ),
      (
        AppIcons.translate,
        loc.subEng,
        disabled
            ? null
            : () => open(
                legacy
                    ? SubIndoPage(
                        source: EnglishSource(),
                        pageTitle: loc.subEng,
                        searchHint: loc.subEngSearchHint,
                      )
                    : AndroidLangSourcePage(
                        source: EnglishSource(),
                        title: loc.subEng,
                        searchHint: loc.subEngSearchHint,
                      ),
              ),
      ),
      (
        AppIcons.fileAdd,
        loc.homeRequest,
        () => open(const AndroidRequestsPage()),
      ),
      if (NovaWorldPage.supported)
        (
          AppIcons.gameController03,
          'Nova World',
          () => open(const NovaWorldPage()),
        )
      else
        (AppIcons.clock01, loc.tabTerbaru, onUpdates),
    ];
    return Semantics(
      container: true,
      label: loc.homeShortcuts,
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, AppSpacing.xs, gutter, 0),
        child: AppCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: LayoutBuilder(
            builder: (context, box) {
              final palette = context.appColors;
              final scale = MediaQuery.textScalerOf(context).scale(12);
              final columns = box.maxWidth >= 8 * scale * 6.6
                  ? 8
                  : box.maxWidth >= 4 * (scale * 5 + AppSpacing.sm)
                  ? 4
                  : 2;
              final inline =
                  box.maxWidth / columns >=
                  scale * 5.6 + AppIconSize.md + AppSpacing.lg;
              return Wrap(
                runSpacing: AppSpacing.sm,
                children: [
                  for (final (icon, label, tap) in items)
                    SizedBox(
                      width: box.maxWidth / columns,
                      child: Tooltip(
                        message: label,
                        excludeFromSemantics: true,
                        child: AppPressable(
                          transparentSurface: true,
                          enabled: tap != null,
                          onTap: tap,
                          constraints: const BoxConstraints(
                            minHeight: AppSpacing.touchTarget,
                          ),
                          padding: const EdgeInsets.all(AppSpacing.xs),
                          child: Flex(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            direction: inline ? Axis.horizontal : Axis.vertical,
                            spacing: inline ? AppSpacing.sm : AppSpacing.xs,
                            children: [
                              AppIcon(
                                icon,
                                size: AppIconSize.md,
                                color: tap == null
                                    ? palette.textSub
                                    : palette.accent,
                              ),
                              Flexible(
                                child: Text(
                                  label,
                                  style: palette.typography.caption.copyWith(
                                    color: tap == null
                                        ? palette.textSub
                                        : palette.text,
                                  ),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
