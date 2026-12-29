import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/messages/chatPolicyService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidArchivedChatsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatOnboarding.dart';
import 'package:kumaanime/ui/android/pages/messages/androidPolicyPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatActivity.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';
import 'package:kumaanime/features/chat/inbox.dart';

enum _MessagesState {
  checking,
  error,
  unsupported,
  guest,
  locked,
  policy,
  onboarding,
  ready,
}

class AndroidMessagesPage extends StatefulWidget {
  const AndroidMessagesPage({super.key, this.workspaceBuilder, this.onBack});

  final Widget Function(BuildContext context, String uid)? workspaceBuilder;
  final VoidCallback? onBack;

  @override
  State<AndroidMessagesPage> createState() => _AndroidMessagesPageState();
}

class _AndroidMessagesPageState extends State<AndroidMessagesPage>
    with AutomaticKeepAliveClientMixin {
  _MessagesState _state = _MessagesState.checking;
  StreamSubscription<User?>? _authSub;
  String? _authedUid;
  int _evaluation = 0;
  bool _openingSupport = false;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (FirebaseBootstrap.supportsMobile) {
      _authedUid = _activeUid(FirebaseAuth.instance.currentUser);
      _authSub = FirebaseAuth.instance.userChanges().listen(_onAuthChanged);
    }
    _evaluate();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  String? _activeUid(User? user) =>
      user == null || user.isAnonymous ? null : user.uid;

  void _onAuthChanged(User? user) {
    final uid = _activeUid(user);
    if (!mounted || uid == _authedUid) return;
    _authedUid = uid;
    NChatService.instance.reset();
    RoleGate.instance.invalidate();
    setState(() => _state = _MessagesState.checking);
    AndroidShell.of(context)?.refreshNChatNav();
    _evaluate();
  }

  Future<void> _evaluate() async {
    final evaluation = ++_evaluation;
    final uid = _authedUid;
    bool current() =>
        mounted &&
        evaluation == _evaluation &&
        uid == _activeUid(FirebaseAuth.instance.currentUser);
    if (!FirebaseBootstrap.supportsMobile) {
      setState(() => _state = _MessagesState.unsupported);
      return;
    }
    if (uid == null) {
      setState(() => _state = _MessagesState.guest);
      return;
    }
    try {
      final social = SocialService.instance;
      if (!social.isOnline || social.uid != uid) await social.init();
      if (!current()) return;
      if (!social.isOnline || social.uid != uid) {
        setState(() => _state = _MessagesState.error);
        return;
      }
      final allowed = await RoleGate.instance.canUsePrivateChat();
      if (!current()) return;
      if (!allowed) {
        setState(() => _state = _MessagesState.locked);
        return;
      }
      final accepted = await ChatPolicyService.instance.isAccepted();
      if (!current()) return;
      if (!accepted) {
        setState(() => _state = _MessagesState.policy);
        return;
      }
      await NChatService.instance.load();
      if (!current()) return;
      if (!NChatService.instance.isOnboarded) {
        setState(() => _state = _MessagesState.onboarding);
        return;
      }
      final account = NChatAccountService.instance;
      await Future.wait([
        ChatService.instance.loadPrefs(),
        if (!account.isLoadedFor(uid)) account.load(),
      ]);
      if (!current()) return;
      if (social.uid != uid) {
        setState(() => _state = _MessagesState.error);
        return;
      }
      setState(() => _state = _MessagesState.ready);
      AndroidShell.of(context)?.refreshNChatNav();
      TelegramStickerService.instance.restoreFromCloudOnce();
    } catch (error) {
      Logs.messages.log('messages initialization failed: $error');
      if (current()) setState(() => _state = _MessagesState.error);
    }
  }

  Future<void> _recheckRole() async {
    if (_state == _MessagesState.checking) return;
    setState(() => _state = _MessagesState.checking);
    RoleGate.instance.invalidate();
    await _evaluate();
  }

  Future<void> _openSignIn() async {
    final signedIn = await AndroidRoutes.push<bool>(
      context,
      const SessionPage(),
    );
    if (signedIn != true || !mounted) return;
    final user = FirebaseAuth.instance.currentUser;
    if (_activeUid(user) != _authedUid) {
      _onAuthChanged(user);
      return;
    }
    if (_authedUid == null) return;
    // Linking an anonymous account can publish the auth event before its profile is saved.
    final evaluation = ++_evaluation;
    setState(() => _state = _MessagesState.checking);
    await SocialService.instance.init();
    if (!mounted || evaluation != _evaluation) return;
    NChatService.instance.reset();
    RoleGate.instance.invalidate();
    await _evaluate();
  }

  Future<void> _openSupport() async {
    if (_openingSupport) return;
    setState(() => _openingSupport = true);
    try {
      await NChatRoutes.push<void>(
        context,
        const AndroidSupportPage(connectOnOpen: true),
      );
    } finally {
      if (mounted) setState(() => _openingSupport = false);
    }
  }

  Widget _supportEntry(AppLocalizations loc, {bool compact = false}) {
    return ValueListenableBuilder(
      valueListenable: SocialService.instance.profileNotifier,
      builder: (context, profile, _) {
        final role = profile.role.trim().toLowerCase();
        final staff =
            _authedUid != null && (role == 'founder' || role == 'moderator');
        final label = staff ? loc.ncSupport : loc.supportChatOpen;
        void open() {
          FocusScope.of(context).unfocus();
          if (staff) {
            NChatRoutes.push<void>(context, const NChatSupportInboxPage());
          } else {
            _openSupport();
          }
        }

        if (compact) {
          return AppIconButton(
            size: 48,
            icon: AppIcons.customerSupport,
            tooltip: label,
            onPressed: _openingSupport ? null : open,
          );
        }
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: FluentTile(
            icon: AppIcons.customerSupport,
            title: label,
            onTap: open,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final loc = AppLocalizations.of(context);
    final page = _page(loc);
    if (widget.onBack == null ||
        _state == _MessagesState.ready ||
        _state == _MessagesState.policy) {
      return page;
    }
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.ncTabChats, onBack: widget.onBack),
      body: page,
    );
  }

  Widget _page(AppLocalizations loc) {
    switch (_state) {
      case _MessagesState.checking:
        return const SafeArea(
          child: SingleChildScrollView(child: NChatInboxSkeleton()),
        );
      case _MessagesState.unsupported:
        return AndroidStateView(
          kind: AndroidStateKind.error,
          scrollable: true,
          title: loc.msgUnsupportedTitle,
          body: loc.msgUnsupportedBody,
        );
      case _MessagesState.guest:
        return _guestView(loc);
      case _MessagesState.error:
      case _MessagesState.locked:
        final locked = _state == _MessagesState.locked;
        return SafeArea(
          child: ListView(
            children: [
              AndroidStateView(
                kind: locked ? AndroidStateKind.locked : AndroidStateKind.error,
                footnote: locked ? loc.msgLockedRolesLine : null,
                onAction: _recheckRole,
              ),
              _supportEntry(loc),
              const SizedBox(height: AndroidNavBar.height + AppSpacing.xl),
            ],
          ),
        );
      case _MessagesState.policy:
        return AndroidPolicyPage(
          onAccepted: _evaluate,
          onBack:
              widget.onBack ??
              () => AndroidShell.of(context)?.select(AndroidTab.home),
        );
      case _MessagesState.onboarding:
        return AndroidNChatOnboarding(onComplete: _evaluate);
      case _MessagesState.ready:
        final builder = widget.workspaceBuilder;
        if (builder != null) {
          return KeyedSubtree(
            key: ValueKey(_authedUid),
            child: builder(context, _authedUid!),
          );
        }
        return InboxScreen(
          key: ValueKey(_authedUid),
          onBack: widget.onBack,
          archiveBuilder: (_) => const AndroidArchivedChatsPage(),
          uid: _authedUid!,
          support: _supportEntry(loc, compact: true),
        );
    }
  }

  Widget _guestView(AppLocalizations loc) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.xxxl,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.onBack == null) ...[
                  Semantics(
                    header: true,
                    child: Text(
                      loc.ncTabChats,
                      style: context.appColors.typography.display,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                ],
                Text(loc.supportChatTitle, style: AppTypography.title),
                const SizedBox(height: AppSpacing.sm),
                Text(loc.supportChatGuestBody, style: AppTypography.bodySub),
                const SizedBox(height: AppSpacing.xl),
                AppButton.primary(
                  label: loc.supportChatOpen,
                  icon: AppIcons.customerSupport,
                  loading: _openingSupport,
                  expand: true,
                  onPressed: _openingSupport ? null : _openSupport,
                ),
                const SizedBox(height: AppSpacing.xxxl),
                Text(loc.msgGuestTitle, style: AppTypography.subtitle),
                const SizedBox(height: AppSpacing.sm),
                Text(loc.msgGuestBody, style: AppTypography.bodySub),
                const SizedBox(height: AppSpacing.xl),
                AppButton.secondary(
                  label: loc.watchQuotaLogin,
                  icon: AppIcons.login03,
                  expand: true,
                  onPressed: _openSignIn,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NChatSupportInboxPage extends StatefulWidget {
  const NChatSupportInboxPage({super.key});

  @override
  State<NChatSupportInboxPage> createState() => _NChatSupportInboxPageState();
}

class _NChatSupportInboxPageState extends State<NChatSupportInboxPage>
    with WidgetsBindingObserver {
  final _support = SupportChatService.instance;
  StreamSubscription<List<Conversation>>? _subscription;
  StreamSubscription<User?>? _authSubscription;
  List<Conversation> _items = [];
  Object? _error;
  String? _sessionUid;
  bool _loaded = false;
  bool _sessionChanged = false;
  bool _inRoom = false;
  bool _foreground = true;
  int _listener = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionUid = _support.uid;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _authSubscription = FirebaseAuth.instance.userChanges().listen((user) {
      if (!mounted || user?.uid == _sessionUid) return;
      _disconnect();
      setState(() {
        _sessionChanged = true;
        _items = [];
        _loaded = true;
        _error = const SupportChatException(
          'unauthenticated',
          'session_changed',
        );
      });
    });
    _listen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disconnect();
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _listen();
    } else {
      _disconnect();
    }
  }

  void _disconnect() {
    _listener++;
    _subscription?.cancel();
    _subscription = null;
  }

  void _listen() {
    if (_sessionChanged || _inRoom || !_foreground) return;
    _disconnect();
    final listener = _listener;
    bool current() =>
        mounted && _listener == listener && _support.uid == _sessionUid;
    _subscription = _support.watchInbox().listen(
      (items) {
        if (!current()) return;
        unawaited(
          SocialService.instance.hydrateUserProfiles(
            items.map((item) => item.requesterId),
          ),
        );
        setState(() {
          _items = items;
          _loaded = true;
          _error = null;
        });
      },
      onError: (Object error) {
        if (!current()) return;
        Logs.messages.log('support inbox unavailable: $error');
        setState(() {
          _error = error;
          _loaded = true;
          _items = [];
        });
      },
      onDone: () {
        if (!current() || _error != null) return;
        setState(() {
          _error = const SupportChatException('unavailable', 'inbox_closed');
          _loaded = true;
        });
      },
    );
  }

  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loaded = _items.isNotEmpty;
    });
    _listen();
  }

  Future<void> _open(Conversation conversation) async {
    if (_sessionChanged || _inRoom || _support.uid != _sessionUid) return;
    _inRoom = true;
    _disconnect();
    await NChatRoutes.push<void>(
      context,
      AndroidChatRoomPage(
        conversationId: conversation.id,
        kind: NChatKind.support,
        peerInfo: {
          'uid': conversation.ownerId,
          'requesterId': conversation.requesterId,
          'nickname': conversation.name,
          'description': conversation.description,
          'avatar': conversation.avatar,
          'kind': 'support',
        },
      ),
    );
    _inRoom = false;
    if (mounted) _listen();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final error = _error;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.ncSupport),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _retry,
          notificationPredicate: (notification) =>
              !_sessionChanged && notification.depth == 0,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (error != null)
                SliverToBoxAdapter(
                  child: AndroidStateView.error(
                    body: loc.supportChatUnavailable,
                    onAction: _sessionChanged ? null : _retry,
                  ),
                )
              else if (!_loaded)
                const SliverToBoxAdapter(child: NChatInboxSkeleton())
              else if (_items.isEmpty)
                SliverToBoxAdapter(
                  child: AndroidStateView.empty(
                    title: loc.ncNoResults,
                    onAction: _retry,
                  ),
                )
              else
                SliverList.builder(
                  itemCount: _items.length,
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    final uid = _sessionUid!;
                    final mine = item.lastSenderId == uid;
                    final prefs = NChatAccountService.instance;
                    return NChatActivity(
                      key: ValueKey(item.id),
                      conversation: item,
                      myUid: uid,
                      builder: (context, typing, online) =>
                          NChatConversationTile(
                            name: item.name.isEmpty
                                ? item.requesterId
                                : item.name,
                            kind: NChatKind.support,
                            preview:
                                prefs.isLoadedFor(uid) &&
                                    prefs.prefs.messagePreview
                                ? conversationPreview(loc, item)
                                : loc.ncSendMessage,
                            time: conversationTimeLabel(
                              loc,
                              item.lastMessageAt,
                            ),
                            avatar: item.avatar,
                            userId: item.requesterId,
                            unread: item.unread[uid] ?? 0,
                            mine: mine,
                            typing: typing,
                            online: online,
                            delivery: mine
                                ? nchatReceipt(item, uid, item.lastMessageAt)
                                : null,
                            onTap: () => _open(item),
                          ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
