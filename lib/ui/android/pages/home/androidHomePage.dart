import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/world/nova_world_page.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/features/content/browse/browse.dart'
    show NovaContentPage;
import 'package:kumaanime/features/content/content.dart'
    show ContentRepository, ContentFailure;
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmPage.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmDetailPage.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmCard.dart';
import 'package:kumaanime/features/content/admin/admin.dart'
    show NovaContentAdminPage;
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/app/update.dart';
import 'package:kumaanime/core/app/version.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:kumaanime/ui/models/widgets/cards/resumeBanner.dart';
import 'package:kumaanime/ui/models/widgets/cards/historyPoster.dart';
import 'package:kumaanime/ui/models/widgets/miniResumePlayer.dart';
import 'package:kumaanime/ui/android/pages/lang/androidLangCard.dart';
import 'package:kumaanime/ui/android/logic/quickListActions.dart';
import 'package:kumaanime/ui/android/pages/account/androidAccountPage.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/account/friendRequestListener.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/ui/android/pages/genres/androidGenresPage.dart';
import 'package:kumaanime/ui/android/pages/lang/androidLangDetailPage.dart';
import 'package:kumaanime/ui/android/pages/lang/androidLangSourcePage.dart';
import 'package:kumaanime/ui/android/pages/news/androidNewsPage.dart';
import 'package:kumaanime/features/requests/requests.dart'
    show AndroidRequestsPage;
import 'package:kumaanime/ui/android/pages/search/androidSearchPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/providers/mainNavProvider.dart';
import 'package:kumaanime/ui/pages/genres.dart';
import 'package:kumaanime/ui/pages/search.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/ui/pages/subIndo.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/ui/android/pages/settings/androidNotificationsPage.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';

part 'homeHeader.dart';
part 'homeSpotlight.dart';
part 'homeAnime.dart';
part 'homeFilms.dart';
part 'homeMusic.dart';

class AndroidHomePage extends StatefulWidget {
  const AndroidHomePage({
    super.key,
    this.useLegacyNavigation = false,
    this.onViewAllPressed,
    this.onSettingsPressed,
    this.onUpdatesPressed,
    this.onMusicPressed,
  });

  final bool useLegacyNavigation;
  final VoidCallback? onViewAllPressed;
  final VoidCallback? onSettingsPressed;
  final VoidCallback? onUpdatesPressed;
  final VoidCallback? onMusicPressed;

  @override
  State<AndroidHomePage> createState() => _AndroidHomePageState();
}

class _AndroidHomePageState extends State<AndroidHomePage> {
  final _films = GlobalKey<_HomeFilmsState>();
  final _music = GlobalKey<_MusicDiscoveryState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<MainNavProvider>();
      if (!provider.discoverDataLoaded && !provider.discoverLoading) {
        provider.loadDiscoverItems();
      }
    });
  }

  Future<void> _refresh() async {
    final provider = context.read<MainNavProvider>();
    await Future.wait([
      provider.loadDiscoverItems(),
      provider.refreshHome(),
      if (_films.currentState case final films?) films.load(),
      if (_music.currentState case final music?) music.reload(),
    ]);
  }

  // AndroidShell extends its body beneath the dock, so MediaQuery already
  // includes its measured height. Only the floating player is outside it.
  double _bottomInset(BuildContext context, bool hasMusic) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (!hasMusic) return bottom + AppSpacing.lg;
    return bottom + NovaResponsive.floatingPlayerClearance(context);
  }

  void _updates() =>
      (widget.onUpdatesPressed ??
      () => AndroidShell.of(context)?.select(AndroidTab.updates))();
  void _listen() =>
      (widget.onMusicPressed ??
      () => AndroidShell.of(context)?.select(AndroidTab.music))();
  void _library() =>
      (widget.onViewAllPressed ??
      () => AndroidShell.of(context)?.select(AndroidTab.library))();
  void _settings() =>
      (widget.onSettingsPressed ??
      () => AndroidShell.of(context)?.select(AndroidTab.settings))();

  @override
  Widget build(BuildContext context) {
    final legacy = widget.useLegacyNavigation;
    final body = SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1360),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final gutter = AppSpacing.gutter(width);
              final wide =
                  width >= 640 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 24;
              final hasMusic = context.select<MusicController, bool>(
                (music) => music.current != null,
              );
              final bottom = legacy
                  ? width >= 700
                        ? MediaQuery.paddingOf(context).bottom + 32
                        : NovaResponsive.shellBottomClearance(context)
                  : _bottomInset(context, hasMusic);
              final header = _Greeting(
                onSettings: _settings,
                onUpdates: _updates,
              );
              final search = _HomeSearch(legacy: legacy);
              return RefreshIndicator(
                color: context.appColors.accent,
                backgroundColor: context.appColors.sheet,
                onRefresh: _refresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (!wide)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 0),
                        sliver: SliverToBoxAdapter(child: header),
                      ),
                    PinnedHeaderSliver(
                      child: ColoredBox(
                        color: context.appColors.background,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            gutter,
                            AppSpacing.xs,
                            gutter,
                            AppSpacing.sm,
                          ),
                          child: wide
                              ? Row(
                                  children: [
                                    Expanded(child: header),
                                    const SizedBox(width: AppSpacing.lg),
                                    Expanded(child: search),
                                  ],
                                )
                              : search,
                        ),
                      ),
                    ),
                    SliverList.list(
                      children: [
                        const AppEntrance(child: _HomeSpotlight()),
                        AppEntrance(
                          index: 1,
                          child: _Shortcuts(
                            gutter: gutter,
                            legacy: legacy,
                            onMusic: _listen,
                            onUpdates: _updates,
                          ),
                        ),
                        AppEntrance(
                          index: 2,
                          child: _Watching(
                            width: width,
                            gutter: gutter,
                            onLibrary: _library,
                          ),
                        ),
                        _Listening(
                          width: width,
                          gutter: gutter,
                          onMusic: _listen,
                        ),
                        _Episodes(
                          width: width,
                          gutter: gutter,
                          onUpdates: _updates,
                        ),
                        _AnimeRail(
                          kind: _RailKind.recommended,
                          width: width,
                          gutter: gutter,
                        ),
                        _HomeFilms(key: _films, width: width, gutter: gutter),
                        _MusicDiscovery(
                          key: _music,
                          width: width,
                          gutter: gutter,
                          onMusic: _listen,
                        ),
                        _AnimeRail(
                          kind: _RailKind.airing,
                          width: width,
                          gutter: gutter,
                        ),
                        _AnimeRail(
                          kind: _RailKind.planned,
                          width: width,
                          gutter: gutter,
                        ),
                        SizedBox(height: bottom),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    return legacy
        ? ColoredBox(color: context.appColors.background, child: body)
        : body;
  }
}
