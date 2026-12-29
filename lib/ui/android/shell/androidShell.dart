import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/home/androidHomePage.dart';
import 'package:kumaanime/ui/android/pages/library/androidLibraryPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/android/pages/account/androidAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/updates/androidUpdatesPage.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidResumeBar.dart';
import 'package:kumaanime/ui/models/widgets/tabStage.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:provider/provider.dart';

enum AndroidTab { home, updates, music, library, messages, settings }

class AndroidShell extends StatefulWidget {
  const AndroidShell({super.key});

  static final GlobalKey<AndroidShellState> shellKey =
      GlobalKey<AndroidShellState>();

  static AndroidShellState? of(BuildContext context) {
    if (!context.mounted) return shellKey.currentState;
    return context.findAncestorStateOfType<AndroidShellState>() ??
        shellKey.currentState;
  }

  @override
  State<AndroidShell> createState() => AndroidShellState();
}

class AndroidShellState extends State<AndroidShell> {
  static const int _nchatTabMessages = 0;
  static const int _nchatTabProfile = 1;
  static const int _nchatTabSettings = 2;

  AndroidTab _tab = AndroidTab.home;
  int _nchatTab = _nchatTabMessages;
  bool _nchatProfileBuilt = false;
  bool _nchatSettingsBuilt = false;
  final Set<AndroidTab> _built = {AndroidTab.home};
  bool _popInvoked = false;
  final _unread = ValueNotifier<int>(0);
  StreamSubscription<List<Conversation>>? _unreadSub;
  Timer? _retryUnread;
  String? _unreadUid;

  AndroidTab get currentTab => _tab;

  bool get _nchatReady =>
      ChatService.instance.available && NChatService.instance.isOnboarded;

  void refreshNChatNav() {
    if (!mounted) return;
    _watchUnread();
    setState(() {});
  }

  void select(AndroidTab tab) {
    if (tab == _tab) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = tab;
      _built.add(tab);
      _nchatTab = _nchatTabMessages;
    });
  }

  @override
  void initState() {
    super.initState();
    _watchUnread();
  }

  void _watchUnread() {
    final chat = ChatService.instance;
    final uid = chat.available ? chat.uid : null;
    if (_unreadUid == uid && _unreadSub != null) return;
    _retryUnread?.cancel();
    _unreadSub?.cancel();
    _unreadSub = null;
    if (_unreadUid != uid) {
      _unreadUid = uid;
      _unread.value = 0;
      _nchatTab = _nchatTabMessages;
      _nchatProfileBuilt = _nchatSettingsBuilt = false;
    }
    if (uid == null) return;
    _unreadSub = chat.watchConversations().listen(
      (list) {
        if (uid != chat.uid) return;
        int total = 0;
        for (final c in list) {
          final unread = c.unread[uid] ?? 0;
          total += unread > 0
              ? unread
              : chat.unreadMarks.contains(c.id)
              ? 1
              : 0;
        }
        if (mounted) _unread.value = total;
      },
      onError: (Object error) {
        if (mounted && uid == _unreadUid) _unread.value = 0;
      },
      onDone: () {
        if (!mounted || uid != _unreadUid) return;
        _unreadSub = null;
        if (uid == chat.uid)
          _retryUnread = Timer(const Duration(seconds: 5), _watchUnread);
      },
    );
  }

  @override
  void dispose() {
    _retryUnread?.cancel();
    _unreadSub?.cancel();
    _unread.dispose();
    super.dispose();
  }

  Future<void> _onPop() async {
    if (_tab == AndroidTab.messages && _nchatTab != _nchatTabMessages) {
      setState(() => _nchatTab = _nchatTabMessages);
      return;
    }
    if (_tab != AndroidTab.home) {
      select(AndroidTab.home);
      return;
    }
    if (_popInvoked) {
      await SystemNavigator.pop();
      return;
    }
    const exitWindow = Duration(seconds: 3);
    AppNotification.info(
      AppLocalizations.of(context).mainNavExitPrompt,
      duration: exitWindow,
    );
    _popInvoked = true;
    Future.delayed(exitWindow, () => _popInvoked = false);
  }

  void _selectNChatTab(int index) {
    if (!_nchatReady || index == _nchatTab) return;
    setState(() {
      _nchatTab = index;
      if (index == _nchatTabProfile) _nchatProfileBuilt = true;
      if (index == _nchatTabSettings) _nchatSettingsBuilt = true;
    });
  }

  Widget _messagesStack() {
    return NChatFontScope(
      child: TabStage(
        index: _nchatReady ? _nchatTab : _nchatTabMessages,
        children: [
          const AndroidMessagesPage(),
          if (_nchatProfileBuilt)
            AndroidAccountPage(
              embedded: true,
              active:
                  _tab == AndroidTab.messages && _nchatTab == _nchatTabProfile,
            )
          else
            const SizedBox.shrink(),
          if (_nchatSettingsBuilt)
            const AndroidNChatSettingsPage(embedded: true)
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _page(AndroidTab tab) {
    if (!_built.contains(tab)) return const SizedBox.shrink();
    switch (tab) {
      case AndroidTab.home:
        return const AndroidHomePage();
      case AndroidTab.music:
        return const MusicPage();
      case AndroidTab.updates:
        return const AndroidUpdatesPage();
      case AndroidTab.library:
        return const AndroidLibraryPage();
      case AndroidTab.messages:
        return _messagesStack();
      case AndroidTab.settings:
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: FluentAppBar(
            title: AppLocalizations.of(context).settingsTitle,
            onBack: () => select(AndroidTab.home),
          ),
          body: const AndroidSettingsPage(),
        );
    }
  }

  List<AndroidNavItem> _navItems(AppLocalizations loc, int unread) {
    if (_tab == AndroidTab.messages && _nchatReady) {
      return [
        AndroidNavItem(
          icon: AppIcons.message01,
          label: loc.navMessages,
          badge: unread,
        ),
        AndroidNavItem(icon: AppIcons.userCircle, label: loc.ncProfile),
        AndroidNavItem(icon: AppIcons.settings01, label: loc.ncSettings),
      ];
    }
    return [
      AndroidNavItem(icon: AppIcons.home01, label: loc.navHome),
      AndroidNavItem(icon: AppIcons.clock01, label: loc.tabTerbaru),
      AndroidNavItem(icon: NovaIcons.music, label: loc.navMusic),
      AndroidNavItem(icon: AppIcons.bookmark01, label: loc.navLibrary),
      AndroidNavItem(
        icon: AppIcons.message01,
        label: loc.navMessages,
        badge: unread,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final showResume = _tab == AndroidTab.updates || _tab == AndroidTab.library;
    final hasMusic = context.select<MusicController, bool>(
      (m) => m.current != null,
    );
    final settings = _tab == AndroidTab.settings;
    final useRail = !settings && NovaResponsive.useSideRail(context);
    final railInset = useRail
        ? AppSpacing.navRailWidth + 14 + MediaQuery.paddingOf(context).left
        : 0.0;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final navBottom =
        MediaQuery.paddingOf(context).bottom +
        (settings || useRail
            ? AppSpacing.navBottomGap
            : AppSpacing.navBottomGap + AndroidNavBar.height);
    final nchatSubNav = _tab == AndroidTab.messages && _nchatReady;
    final activeNavIndex = nchatSubNav ? _nchatTab : _tab.index;
    void onNavSelect(int i) =>
        nchatSubNav ? _selectNChatTab(i) : select(AndroidTab.values[i]);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onPop();
      },
      child: Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(
                left: railInset,
                bottom: hasMusic && !keyboardOpen && _tab == AndroidTab.messages
                    ? NovaResponsive.floatingPlayerClearance(context)
                    : 0,
              ),
              child: TabStage(
                index: _tab.index,
                children: AndroidTab.values.map(_page).toList(),
              ),
            ),
            if (useRail)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: ValueListenableBuilder<int>(
                  valueListenable: _unread,
                  builder: (context, unread, _) => NovaGlassRail(
                    index: activeNavIndex,
                    onSelect: onNavSelect,
                    items: _navItems(
                      loc,
                      unread,
                    ).map((e) => e.toGlassItem()).toList(growable: false),
                  ),
                ),
              ),
            if (hasMusic)
              Positioned(
                left: railInset,
                right: 0,
                bottom: navBottom + 6,
                child: Offstage(
                  offstage: keyboardOpen,
                  child: const MusicMiniPlayer(),
                ),
              )
            else if (showResume && !keyboardOpen)
              AndroidResumeBar(
                bottomOffset: navBottom + 6,
                leftOffset: railInset,
              ),
          ],
        ),
        bottomNavigationBar: (settings || useRail || keyboardOpen)
            ? null
            : ValueListenableBuilder<int>(
                valueListenable: _unread,
                builder: (context, unread, _) => AndroidNavBar(
                  index: activeNavIndex,
                  onSelect: onNavSelect,
                  items: _navItems(loc, unread),
                ),
              ),
      ),
    );
  }
}
