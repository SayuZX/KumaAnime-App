import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/home/androidHomePage.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/ui/models/widgets/fluentSideNav.dart';
import 'package:kumaanime/ui/models/widgets/floatyBar/controller.dart';
import 'package:kumaanime/ui/models/widgets/floatyBar/floatyBarView.dart';
import 'package:kumaanime/ui/models/widgets/floatyBar/floatyBottomBar.dart';
import 'package:kumaanime/ui/models/widgets/miniResumePlayer.dart';
import 'package:kumaanime/ui/pages/library.dart';
import 'package:kumaanime/ui/pages/terbaru.dart';
import 'package:kumaanime/ui/pages/settings.dart';
import 'package:kumaanime/ui/pages/genres.dart';
import 'package:kumaanime/ui/pages/subIndo.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/ui/pages/history.dart';
import 'package:kumaanime/ui/pages/messages/messagesEntry.dart';
import 'package:kumaanime/ui/pages/search.dart';
import 'package:kumaanime/ui/pages/settingPages/stats.dart';

enum _Tab {
  home,
  updates,
  genres,
  subIndo,
  english,
  library,
  messages,
  history,
  music,
  settings,
  search;

  String title(AppLocalizations loc) => switch (this) {
    home => loc.navHome,
    updates => loc.navUpdates,
    genres => loc.subIndoGenres,
    subIndo => 'Sub Indo',
    english => 'English',
    library => loc.navLibrary,
    messages => loc.navMessages,
    history => loc.dlTabHistory,
    music => loc.navMusic,
    settings => loc.settingsTitle,
    search => loc.navSearch,
  };

  Object get icon => switch (this) {
    home => AppIcons.home01,
    updates => AppIcons.clock01,
    genres => AppIcons.grid,
    subIndo => AppIcons.subtitle,
    english => AppIcons.translate,
    library => AppIcons.bookmark01,
    messages => AppIcons.message01,
    history => AppIcons.clock02,
    music => NovaIcons.music,
    settings => AppIcons.settings01,
    search => AppIcons.search01,
  };
}

class MainNavigator extends StatefulWidget {
  const MainNavigator({super.key});

  @override
  State<MainNavigator> createState() => MainNavigatorState();
}

class MainNavigatorState extends State<MainNavigator> {
  static const _mobile = [
    _Tab.home,
    _Tab.updates,
    _Tab.music,
    _Tab.library,
    _Tab.history,
    _Tab.settings,
  ];
  final _desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  late final _tabs = _desktop ? _Tab.values : _mobile;
  late final _controller = FloatyBottomBarController(length: _tabs.length);
  late final _english = EnglishSource();
  TextEditingController? _search;
  TextEditingController get searchController =>
      _search ??= TextEditingController();
  final _exitWindow = Stopwatch();

  @override
  void dispose() {
    _controller.currentIndexNotifier.dispose();
    _search?.dispose();
    super.dispose();
  }

  void _select(_Tab tab) => _controller.currentIndex = _tabs.indexOf(tab);

  void _back(bool didPop, Object? result) {
    if (didPop) return;
    if (_controller.currentIndex != 0) return _select(_Tab.home);
    if (_exitWindow.isRunning &&
        _exitWindow.elapsed < const Duration(seconds: 3)) {
      SystemNavigator.pop();
      return;
    }
    _exitWindow
      ..reset()
      ..start();
    AppNotification.info(AppLocalizations.of(context).mainNavExitPrompt);
  }

  Widget _page(int index, AppLocalizations loc) => switch (_tabs[index]) {
    _Tab.home => AndroidHomePage(
      useLegacyNavigation: true,
      onViewAllPressed: () => _select(_Tab.library),
      onMusicPressed: () => _select(_Tab.music),
      onUpdatesPressed: () => _select(_Tab.updates),
      onSettingsPressed: () => _select(_Tab.settings),
    ),
    _Tab.updates => TerbaruPage(isTab: _desktop),
    _Tab.genres => const GenresPage(isTab: true),
    _Tab.subIndo => const SubIndoPage(isTab: true),
    _Tab.english => SubIndoPage(
      source: _english,
      pageTitle: loc.subEng,
      searchHint: loc.subEngSearchHint,
      isTab: true,
    ),
    _Tab.library => LibraryPage(isTab: _desktop),
    _Tab.messages => MessagesEntry(
      embedded: true,
      onBackToAnime: () => _select(_Tab.home),
    ),
    _Tab.history => HistoryPage(isTab: _desktop),
    _Tab.music => const MusicPage(),
    _Tab.settings => SettingsPage(
      isTab: true,
      onExit: () => _select(_Tab.home),
    ),
    _Tab.search => Search(isTab: true, externalController: searchController),
  };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final hasMusic = context.select<MusicController, bool>(
      (music) => music.current != null,
    );
    final pages = FloatyBarView(
      controller: _controller,
      pageBuilder: (index) => _page(index, loc),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _back,
      child: Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: _controller.currentIndexNotifier,
          child: pages,
          builder: (context, index, child) => _desktop
              ? _desktopLayout(context, loc, _tabs[index], child!)
              : _bottomBar(context, hasMusic, loc, _tabs[index], child!),
        ),
        bottomNavigationBar: _desktop && hasMusic
            ? const MusicMiniPlayer()
            : null,
      ),
    );
  }

  Widget _desktopLayout(
    BuildContext context,
    AppLocalizations loc,
    _Tab tab,
    Widget pages,
  ) {
    final inSettings = tab == _Tab.settings;
    return Row(
      children: [
        if (!inSettings)
          FluentSideNav(
            controller: _controller,
            items: [
              for (final destination in _tabs)
                if (destination != _Tab.search)
                  FluentNavItem(
                    icon: destination.icon,
                    label: destination.title(loc),
                  ),
            ],
          ),
        Expanded(
          child: Column(
            children: [
              if (!inSettings && tab != _Tab.home && tab != _Tab.music)
                _desktopTopBar(context, loc, tab),
              Expanded(child: pages),
            ],
          ),
        ),
      ],
    );
  }

  Widget _desktopTopBar(BuildContext context, AppLocalizations loc, _Tab tab) {
    final palette = context.appColors;
    final isSearching = tab == _Tab.search;
    final pageTitle = tab.title(loc);

    return Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: EdgeInsets.symmetric(
        horizontal: NovaResponsive.screenPadding(context),
      ),
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(bottom: BorderSide(color: palette.stroke)),
      ),
      child: Row(
        children: [
          if (isSearching) ...[
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: AppSearchField(
                    controller: searchController,
                    hint: loc.searchHint,
                    autofocus: true,
                    margin: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: () {
                searchController.clear();
                FocusManager.instance.primaryFocus?.unfocus();
                _select(_Tab.home);
              },
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: AppIcon(NovaIcons.close, color: palette.text),
            ),
          ] else ...[
            Expanded(
              child: Text(
                pageTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              onPressed: () {
                _select(_Tab.search);
              },
              tooltip: loc.searchTitle,
              icon: AppIcon(AppIcons.search01, color: palette.text),
            ),
          ],
          const SizedBox(width: 12),

          // User Profile Avatar
          InkWell(
            onTap: () {
              if (storedUserData != null) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => UserStats(userModal: storedUserData!),
                  ),
                );
              } else {
                _select(_Tab.library);
              }
            },
            borderRadius: BorderRadius.circular(16),
            child: ValueListenableBuilder<UserProfile>(
              valueListenable: SocialService.instance.profileNotifier,
              builder: (context, profile, _) => FluentAvatar(
                userId: SocialService.instance.uid,
                avatar: profile.avatar,
                name: profile.resolvedName,
                size: 32,
                decorationId: profile.avatarDecorationId,
                frameId: profile.avatarFrameId,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(
    BuildContext context,
    bool hasMusic,
    AppLocalizations loc,
    _Tab tab,
    Widget pages,
  ) {
    final palette = context.appColors;
    final useOld = currentUserSettings?.useOldNavbar ?? false;
    final ctrl = _controller;
    final showNavBar = tab != _Tab.settings;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final legacy = useOld && MediaQuery.sizeOf(context).width >= 480;
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        (showNavBar ? (legacy ? 76 : AndroidNavBar.height + 14) : 8);

    return Stack(
      children: [
        pages,
        if (showNavBar && legacy && !keyboardOpen)
          FloatyBottomBar(
            controller: ctrl,
            accentColor: palette.accent,
            backgroundColor: palette.sheet.withValues(
              alpha: AppTokens.navFillAlpha,
            ),
            items: [
              FloatyBarItem(title: loc.navHome, icon: Icons.home),
              FloatyBarItem(title: loc.tabTerbaru, icon: Icons.update_rounded),
              FloatyBarItem(
                title: loc.navMusic,
                icon: Icons.graphic_eq_rounded,
              ),
              FloatyBarItem(
                title: loc.navLibrary,
                icon: Icons.bookmark_rounded,
              ),
              FloatyBarItem(title: loc.libHistory, icon: Icons.history_rounded),
            ],
          )
        else if (showNavBar && !keyboardOpen)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AndroidNavBar(
              index: ctrl.currentIndex,
              onSelect: (index) => ctrl.currentIndex = index,
              items: [
                AndroidNavItem(icon: AppIcons.home01, label: loc.navHome),
                AndroidNavItem(icon: AppIcons.clock01, label: loc.tabTerbaru),
                AndroidNavItem(icon: NovaIcons.music, label: loc.navMusic),
                AndroidNavItem(
                  icon: AppIcons.bookmark01,
                  label: loc.navLibrary,
                ),
                AndroidNavItem(
                  icon: Icons.history_rounded,
                  label: loc.dlTabHistory,
                ),
              ],
            ),
          ),
        if (hasMusic)
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom,
            child: Offstage(
              offstage: keyboardOpen,
              child: const MusicMiniPlayer(),
            ),
          )
        else if (showNavBar && tab != _Tab.home && !keyboardOpen)
          MiniResumePlayer(bottomOffset: bottom),
      ],
    );
  }
}
