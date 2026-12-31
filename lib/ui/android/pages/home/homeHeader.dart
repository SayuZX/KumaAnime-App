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
                          child: HeroMode(
                            enabled: !AppAnimations.disabled(context),
                            child: Hero(
                              tag: 'nova-home-profile',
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
        ListenableBuilder(
          listenable: UpdateController.instance,
          builder: (context, _) => ValueListenableBuilder<FriendEntry?>(
            valueListenable: FriendRequestListener.latest,
            builder: (context, request, child) => Badge(
              isLabelVisible:
                  UpdateController.instance.hasPendingUpdates ||
                  request != null,
              backgroundColor: context.appColors.accent,
              alignment: const Alignment(.48, -.5),
              child: child,
            ),
            child: AppIconButton(
              icon: AppIcons.notification03,
              tooltip: UpdateController.instance.hasPendingUpdates
                  ? loc.updAvailableBadge
                  : loc.ntfNotifications,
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

class _Notifications extends StatelessWidget {
  const _Notifications({required this.onUpdates});
  final VoidCallback onUpdates;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final nav = Navigator.of(context);
    final updates = UpdateController.instance;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListenableBuilder(
          listenable: updates,
          builder: (context, _) => FluentNavTile(
            icon: AppIcons.download01,
            title: loc.updateCenter,
            description: updates.checking
                ? loc.updChecking
                : updates.hasPendingUpdates
                ? loc.updAvailableBadge
                : loc.updCheckTooltip,
            onTap: () {
              nav.pop();
              openUpdateCenter(context);
            },
          ),
        ),
        ValueListenableBuilder<FriendEntry?>(
          valueListenable: FriendRequestListener.latest,
          builder: (context, sender, _) {
            if (sender == null) return const SizedBox.shrink();
            return FluentTile(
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
                nav.push(MaterialPageRoute<void>(
                  builder: (_) => const AndroidFriendsPage(showRequests: true),
                ));
              },
            );
          },
        ),
        FluentNavTile(
          icon: AppIcons.clock01,
          title: loc.tabTerbaruEpisodes,
          onTap: () {
            nav.pop();
            onUpdates();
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
    final page = await NovaExploreSheet.show(context);
    if (context.mounted && page != null) AndroidRoutes.push(context, page);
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
          color: context.appColors.layer,
          borderRadius: BorderRadius.circular(AppRadius.md),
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
                      : loc.nvSearch,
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
      (AppIcons.playCircle, loc.dramaTitle, () => open(const NovaContentPage.drama())),
      (AppIcons.bookmark01, loc.nvComics, () => open(const NovaContentPage.comics())),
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
              final columns = box.maxWidth >= items.length * scale * 6.6
                  ? items.length
                  : box.maxWidth >= 5 * (scale * 5 + AppSpacing.sm)
                  ? 5
                  : box.maxWidth >= 3 * (scale * 5 + AppSpacing.sm)
                  ? 3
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
