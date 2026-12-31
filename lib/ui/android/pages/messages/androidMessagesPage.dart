import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/inbox.dart';
import 'package:kumaanime/features/registration/access.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidArchivedChatsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatOnboarding.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatActivity.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';
import 'package:material_ui/material_ui.dart';

class AndroidMessagesPage extends StatefulWidget {
  const AndroidMessagesPage({
    super.key,
    this.workspaceBuilder,
    this.onBack,
    this.access = const ChatRegistrationAccess(),
  });
  final ChatRegistrationAccess access;

  final Widget Function(BuildContext context, String uid)? workspaceBuilder;
  final VoidCallback? onBack;

  @override
  State<AndroidMessagesPage> createState() => _AndroidMessagesPageState();
}

class _AndroidMessagesPageState extends State<AndroidMessagesPage>
    with AutomaticKeepAliveClientMixin {
  ChatEntry _state = ChatEntry.checking;
  StreamSubscription<String?>? _authSub;
  String? _authedUid;
  int _evaluation = 0;
  bool _openingSupport = false;
  bool _openingSession = false;
  bool _finishing = false;
  bool _wasVisible = false;
  final _heroTag = Object();
  bool _agreed = false;
  bool _savingConsent = false;
  bool _consentFailed = false;
  RegistrationStage _stage = RegistrationStage.profile;
  StreamSubscription<String>? _registrationSub;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.access.supported) {
      _authedUid = widget.access.uid;
      _authSub = widget.access.sessions.listen(_onAuthChanged);
      _registrationSub = widget.access.completions.listen((uid) {
        if (!mounted ||
            _authedUid != uid ||
            _openingSession ||
            _finishing ||
            _state == ChatEntry.checking ||
            _state == ChatEntry.ready)
          return;
        _evaluate();
      });
    }
    _evaluate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (!_wasVisible &&
        visible &&
        !_openingSession &&
        !_finishing &&
        (_state == ChatEntry.linking ||
            _state == ChatEntry.welcome && !_savingConsent)) {
      _evaluate();
    }
    _wasVisible = visible;
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _registrationSub?.cancel();
    super.dispose();
  }

  void _onAuthChanged(String? uid) {
    if (!mounted || uid == _authedUid) return;
    _authedUid = uid;
    _agreed = _savingConsent = _consentFailed = false;
    _finishing = false;
    _evaluation++;
    widget.access.reset();
    setState(() => _state = ChatEntry.checking);
    AndroidShell.of(context)?.refreshNChatNav();
    if (!_openingSession) _evaluate();
  }

  Future<void> _evaluate() async {
    final evaluation = ++_evaluation;
    final uid = _authedUid;
    bool current() =>
        mounted && evaluation == _evaluation && uid == widget.access.uid;
    if (!widget.access.supported) {
      setState(() => _state = ChatEntry.unsupported);
      return;
    }
    if (uid == null) {
      setState(() => _state = ChatEntry.guest);
      return;
    }
    try {
      final destination = await widget.access.evaluate(
        uid,
        active: current,
      );
      if (!current()) return;
      setState(() {
        _stage = destination.stage ?? RegistrationStage.profile;
        _state = destination.entry;
      });
      if (_state == ChatEntry.ready)
        AndroidShell.of(context)?.refreshNChatNav();
    } catch (error) {
      Logs.messages.log('messages initialization failed: ${error.runtimeType}');
      if (current()) setState(() => _state = ChatEntry.error);
    } finally {
      if (current()) _finishing = false;
    }
  }

  Future<void> _recheckRole() async {
    if (_state == ChatEntry.checking) return;
    setState(() => _state = ChatEntry.checking);
    widget.access.reset();
    await _evaluate();
  }

  void _leave() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      AndroidShell.of(context)?.select(AndroidTab.home);
    }
  }

  Future<void> _openSession({bool register = false, String? resumeUid}) async {
    if (_openingSession) return;
    _openingSession = true;
    try {
      await AndroidRoutes.push<bool>(
        context,
        SessionPage(
          fromChat: true,
          startRegistration: register,
          resumeUid: resumeUid,
          heroTag: _heroTag,
        ),
      );
    } finally {
      _openingSession = false;
    }
    if (!mounted) return;
    final uid = widget.access.uid;
    if (uid == null && _authedUid == null && _state == ChatEntry.guest) return;
    _authedUid = uid;
    setState(() => _state = ChatEntry.checking);
    widget.access.reset();
    await _evaluate();
  }

  Future<void> _activate() async {
    final owner = _authedUid;
    if (owner == null || !_agreed || _savingConsent) return;
    setState(() {
      _savingConsent = true;
      _consentFailed = false;
    });
    final accepted = await widget.access.accept(owner).timeout(
      const Duration(seconds: 30), onTimeout: () => false,
    );
    if (!mounted || owner != _authedUid) return;
    setState(() {
      _savingConsent = false;
      _consentFailed = !accepted;
      if (accepted) _state = ChatEntry.checking;
    });
    if (accepted) await _evaluate();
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
    if (_state == ChatEntry.ready) {
      return widget.workspaceBuilder == null ? page : AppEntrance(child: page);
    }
    if (widget.onBack == null ||
        _state == ChatEntry.guest ||
        _state == ChatEntry.welcome ||
        _state == ChatEntry.linking ||
        _state == ChatEntry.onboarding) {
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
      case ChatEntry.checking:
        return const SafeArea(
          child: SingleChildScrollView(child: NChatInboxSkeleton()),
        );
      case ChatEntry.unsupported:
        return AndroidStateView(
          kind: AndroidStateKind.error,
          scrollable: true,
          title: loc.msgUnsupportedTitle,
          body: loc.msgUnsupportedBody,
        );
      case ChatEntry.guest:
        return NChatWelcome(
          heroTag: _heroTag,
          onStart: () => _openSession(register: true),
          onLogin: _openSession,
          onBack: widget.onBack,
          extra: AppButton.subtle(
            label: loc.supportChatOpen,
            icon: AppIcons.customerSupport,
            loading: _openingSupport,
            expand: true,
            onPressed: _openingSupport ? null : _openSupport,
          ),
        );
      case ChatEntry.welcome:
        return NChatWelcome(
          accountName: widget.access.profile.resolvedName,
          onBack: _savingConsent ? null : _leave,
          loading: _savingConsent,
          onStart: _agreed ? _activate : null,
          acceptance: Column(
            children: [
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _agreed,
                onChanged: _savingConsent ? null : (value) => setState(() => _agreed = value == true),
                title: Text(loc.chatpAgree, style: context.appColors.typography.body),
              ),
              if (_consentFailed) NChatRegistrationError(loc.chatpAcceptFailed),
            ],
          ),
        );
      case ChatEntry.linking:
        return NChatOnboardingScaffold(
          step: 3,
          onBack: _leave,
          child: NChatRegistrationStep(
            child: NChatRegistrationHeader(
              title: loc.nrFinishVerification,
              description: loc.nrVerifyLater,
            ),
            actions: NChatRegistrationButton(
              label: loc.nrResume,
              onPressed: () => _openSession(resumeUid: _authedUid),
            ),
          ),
        );
      case ChatEntry.error:
      case ChatEntry.locked:
        final locked = _state == ChatEntry.locked;
        return SafeArea(
          child: ListView(
            children: [
              AndroidStateView(
                kind: locked ? AndroidStateKind.locked : AndroidStateKind.error,
                footnote: locked ? loc.msgLockedRolesLine : null,
                onAction: _recheckRole,
              ),
              _supportEntry(loc),
              const SizedBox(height: AppSpacing.lg),
            ],
          ),
        );
      case ChatEntry.onboarding:
        return AndroidNChatOnboarding(
          key: ValueKey((_authedUid, _stage)),
          uid: _authedUid!,
          initial: _stage,
          advance: (uid, stage) async {
            final newProfile = _stage == RegistrationStage.profile && stage == RegistrationStage.privacy;
            if (stage == RegistrationStage.complete || newProfile) _finishing = true;
            try {
              if (newProfile) {
                await widget.access.activate(uid);
                if (mounted && uid == _authedUid) await _evaluate();
                return;
              }
              await widget.access.advance(uid, stage);
            } on Exception {
              _finishing = false;
              rethrow;
            }
          },
          summary: () => widget.access.profile,
          onBack: _leave,
          onComplete: _evaluate,
        );
      case ChatEntry.ready:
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
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    setState(() => _foreground = foreground);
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
        child: TickerMode(
          enabled: _foreground,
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
      ),
    );
  }
}
