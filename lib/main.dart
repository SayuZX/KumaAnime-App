import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/app/values.dart';
import 'package:app_links/app_links.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:kumaanime/core/app/desktopStorageMigration.dart';
import 'package:kumaanime/core/app/emojiFontService.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/features/app_icons/controllers/app_icon_controller.dart';
import 'package:kumaanime/features/badges/badges.dart' show BadgeController, NovaBadgeUnlock;
import 'package:kumaanime/features/cosmetics/services/cosmetic_cdn_service.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/email_verification.dart';
import 'package:kumaanime/features/registration/recovery.dart';
import 'package:kumaanime/features/progression/daily_login.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart' show NovaEventScope;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart'
    show ContentTracking;
import 'package:kumaanime/features/content/downloads/downloads.dart'
    show ContentDownloads;
import 'package:kumaanime/features/content/browse/browse.dart'
    show NovaContentDetailPage;
import 'package:kumaanime/features/nchat/calls/widgets/call_session_host.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/media/media_session.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/features/nchat/quests/quests.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/protection.dart';
import 'package:kumaanime/features/nchat/settings/security/totp.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanInvitePage.dart';
import 'package:kumaanime/features/nchat/nchat.dart' show openSpaceLink;
import 'package:kumaanime/core/messages/messageNotifier.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCallPage.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidIncomingCallPage.dart';
import 'package:kumaanime/features/requests/requests.dart' show RequestNotifier;
import 'package:kumaanime/core/auth/repositories/auth_repository_impl.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/app/version.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/core/data/downloadHistory.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/theme.dart';
import 'package:kumaanime/core/security/securityInit.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:kumaanime/ui/models/widgets/kumaSecureWidget.dart';
import 'package:kumaanime/ui/models/widgets/themeTransition.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/core/services/watchQuotaService.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:kumaanime/ui/models/providers/mainNavProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/android/pages/account/friendRequestListener.dart';
import 'package:kumaanime/ui/models/sources.dart';
import 'package:kumaanime/ui/models/widgets/appWrapper.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/pages/mainNav.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/controllers/settings_cache_policy.dart';
import 'package:kumaanime/features/startup/startup.dart';
import 'package:kumaanime/features/startup/controllers/startup_tasks.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/services/music_audio_service.dart';
import 'package:fvp/fvp.dart' as fvp;

class _HttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..userAgent = AppValues.defaultClientUserAgent;
  }
}

final _notifications = NotificationRouter(KumaAnime.navigatorKey);

void _applyEdgeToEdge() {
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ),
  );
}

void main(List<String> args) {
  final startupWatch = Stopwatch()..start();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    StartupReport.record('flutter', details.exception, details.stack ?? StackTrace.current);
  };
  binding.platformDispatcher.onError = (error, stack) {
    StartupReport.record('unhandled', error, stack);
    return true;
  };
  HttpOverrides.global = _HttpOverrides();
  NovaCosmeticCdnService.instance.useAppDefaults();
  _applyEdgeToEdge();

  runApp(
    _StartupBootstrap(
      startupWatch: startupWatch,
      warm: Platform.isAndroid && args.contains('--nova-warm'),
    ),
  );
}

class _StartupBootstrap extends StatefulWidget {
  const _StartupBootstrap({required this.startupWatch, required this.warm});

  final Stopwatch startupWatch;
  final bool warm;

  @override
  State<_StartupBootstrap> createState() => _StartupBootstrapState();
}

class _StartupBootstrapState extends State<_StartupBootstrap> {
  static const _startupTimeout = Duration(seconds: 15);

  final _revealed = Completer<void>();
  bool _ready = false;
  ThemePreset? _initialPreset;
  Object? _error;
  bool _retrying = false;
  int _attempt = 0;
  AuthProvider? _authProvider;
  MusicController? _music;
  (String?, bool)? _identity;
  int _revision = 0;

  void _sessionChanged() {
    final auth = _authProvider;
    if (auth == null || auth.isRestoring) return;
    final next = (auth.user?.uid, auth.isAnonymous);
    if (next == _identity) return;
    _identity = next;
    if (auth.isAnonymous) DailyLogin.instance.clear();
    final revision = ++_revision;
    if (revision > 1) {
      MessageNotifier.instance.stop();
      RequestNotifier.instance.stop();
      CallService.instance.stop();
      NChatService.instance.reset();
      MediaSession.instance.detach();
      NChatSettings.instance.detach();
    }
    unawaited(_restartAccountServices(revision));
  }

  Future<void> _restartAccountServices(int revision) async {
    bool current() => mounted && revision == _revision;
    unawaited(startService('daily-login', () => DailyLogin.instance.sync(_authProvider)));
    if (!await startService('social', () => SocialService.instance.init()) || !current()) return;
    if (!await startService('chat', _restoreNChat) || !current()) return;
    unawaited(startService('media', () => MediaSession.instance.start(KumaAnime.navigatorKey, _revealed.future)));
    AndroidShell.shellKey.currentState?.refreshNChatNav();
    await _revealed.future;
    if (!current()) return;
    unawaited(startService('inbox', _notifications.start));
    await startService('calls', () async {
      final calls = CallService.instance;
      calls.onPresent = (controller) {
        final incoming = !controller.isCaller && controller.phase == CallPhase.ringing;
        KumaAnime.navigatorKey.currentState?.push(MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => NChatLockGate(
            child: incoming
                ? AndroidIncomingCallPage(call: controller)
                : AndroidCallPage(controller: controller),
          ),
        ));
      };
      await calls.start();
      final pending = CallService.pendingNotificationAction;
      if (current() && pending != null) {
        CallService.pendingNotificationAction = null;
        await calls.handleNotificationAction(pending['action'] ?? '', pending);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initialize());
    });
  }

  @override
  void dispose() {
    _revision++;
    MediaSession.instance.detach();
    _authProvider?.removeListener(_sessionChanged);
    _authProvider?.dispose();
    SecurityInit.dispose();
    RequestNotifier.instance.stop();
    super.dispose();
  }

  Future<void> _initialize() async {
    if (_retrying) return;
    final attempt = ++_attempt;
    if (_error != null) setState(() => _retrying = true);

    try {
      // This must finish before any dependency opens its own storage path.
      // Keep it outside the timeout: timing out a copy does not cancel it.
      if (Platform.isWindows || Platform.isLinux) {
        await DesktopStorageMigration.initialize();
      }
      await _initializeCriticalPath(attempt).timeout(_startupTimeout);
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _ready = true;
        _error = null;
        _retrying = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Logs.app.log(
          '[STARTUP] First app frame rendered in '
          '${widget.startupWatch.elapsedMilliseconds}ms',
        );
        if (!mounted || attempt != _attempt) return;
        final auth = _authProvider;
        auth?.addListener(_sessionChanged);
        _sessionChanged();
        unawaited(_initBackgroundServices(auth, _revealed.future));
      });
    } catch (error, stack) {
      Logs.app.log('[STARTUP] Critical initialization failed: ${error.runtimeType}');
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'Nova startup',
        ),
      );
      if (!mounted || attempt != _attempt) return;
      // A timeout does not cancel the work. Invalidate late completions now,
      // rather than letting them update the retry screen or the next session.
      _attempt++;
      setState(() {
        _error = error;
        _retrying = false;
      });
    }
  }

  Future<void> _loadPreferences(int attempt) async {
    await Hive.initFlutter(!Platform.isAndroid ? 'kumaanime' : null);
    if (!mounted || attempt != _attempt) return;
    await Hive.openBox(HiveBox.kumaanime.boxName);
    if (!mounted || attempt != _attempt) return;
    await NChatPrefsService.instance.load();
    final preset = await loadAndAssignSettings(
      isCurrent: () => mounted && attempt == _attempt,
    );
    if (!mounted || attempt != _attempt) return;
    SettingsCachePolicy.start();
    setState(() => _initialPreset = preset);
  }

  Future<void> _initializeCriticalPath(int attempt) async {
    final securityReady = await SecurityInit.initialize();
    Logs.app.log('[STARTUP] Security verification: $securityReady');
    if (!securityReady) throw const _VerificationFailed();

    // The local preference read starts the settle independently of the
    // package-info channel. Only the reveal needs every dependency ready.
    await Future.wait([AppVersion.init(), _loadPreferences(attempt)]);
    if (!mounted || attempt != _attempt) return;
    if (FirebaseBootstrap.supportsMobile) {
      unawaited(startService('messaging-handler', () {
        FirebaseMessaging.onBackgroundMessage(kumaBackgroundMessageHandler);
      }));
      if (Platform.isIOS) {
        unawaited(startService('apple-actions', NotificationController.bindAppleActions));
      }
      final firebaseReady = await _firebaseReady();
      if (!mounted || attempt != _attempt) return;
      if (firebaseReady) {
        _authProvider?.dispose();
        _authProvider = AuthProvider(
          AuthRepositoryImpl(
            UserRepository(),
            verifySecondFactor: (resolver) async {
              final context =
                  KumaAnime.navigatorKey.currentState?.overlay?.context;
              return context == null
                  ? null
                  : resolveAuthenticator(context, resolver);
            },
          ),
        );
      }
    }

    if (!Platform.isAndroid) {
      fvp.registerWith(
        options: {
          'platforms': ['windows', 'linux', 'macos'],
          'video.decoders': FvpWrapper.hardwareDecoders,
        },
      );
    }

    if (Platform.isWindows || Platform.isLinux) {
      await windowManager.ensureInitialized();
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.setResizable(true);
    }

    final music = await MusicAudioService.initialize();
    if (!mounted || attempt != _attempt) return;
    _music = music;

    Logs.app.log(
      '[STARTUP] Critical path ready in '
      '${widget.startupWatch.elapsedMilliseconds}ms',
    );
  }

  void _onRevealed() {
    _revealed.complete();
    final overlay = KumaAnime.navigatorKey.currentState?.overlay;
    if (overlay != null) unawaited(showLaunchPrompts(overlay.context));
  }

  Color? _openingBackground(BuildContext context) {
    if (AppThemeMode.fromSettings(currentUserSettings) != AppThemeMode.system) {
      return appTheme.background;
    }
    if (currentUserSettings?.amoledBackground == true &&
        MediaQuery.platformBrightnessOf(context) == Brightness.dark) {
      return NovaPalette.amoled.background;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final preset = _initialPreset;
    if (_error == null) {
      return NovaOpening(
        ready: _ready,
        onRevealed: _onRevealed,
        preferencesReady: preset != null,
        reduceMotion: widget.warm || _attempt > 1 || AppAnimations.reduce,
        background: preset == null ? null : _openingBackground(context),
        child: !_ready
            ? const SizedBox.expand()
            : MultiProvider(
                providers: [
                  ChangeNotifierProvider(
                    create: (context) => AppProvider(preset: preset!),
                  ),
                  ChangeNotifierProvider(
                    lazy: false,
                    create: (_) {
                      final home = MainNavProvider();
                      unawaited(startService('home', home.init));
                      return home;
                    },
                  ),
                  ChangeNotifierProvider(create: (context) => AudioProvider()),
                  ChangeNotifierProvider.value(value: _music!),
                  ChangeNotifierProvider.value(value: AudioFxService.instance),
                  if (_authProvider != null)
                    ChangeNotifierProvider.value(value: _authProvider!),
                ],
                child: const KumaSecureWidget(child: KumaAnime()),
              ),
      );
    }

    final platform = MediaQuery.platformBrightnessOf(context);
    final locale = currentUserSettings?.locale;
    return StartupFailure(
      colors:
          preset?.resolve(currentUserSettings, platform) ??
          (platform == Brightness.dark ? AppColors.dark : AppColors.light),
      locale: locale == null ? null : Locale(locale),
      timedOut: _error is TimeoutException,
      verificationFailed: _error is _VerificationFailed,
      retrying: _retrying,
      onRetry: _initialize,
    );
  }
}

class _VerificationFailed implements Exception {
  const _VerificationFailed();
}

Future<bool> _firebaseReady() async {
  try {
    return await FirebaseBootstrap.ensureInitialized().timeout(const Duration(seconds: 4));
  } on TimeoutException catch (error, stack) {
    StartupReport.record('firebase', error, stack);
    return FirebaseBootstrap.initialized;
  }
}

Future<void> _initBackgroundServices(AuthProvider? auth, Future<void> revealed) async {
  unawaited(startService('runtime-keys', RuntimeKeys.load));
  unawaited(startService('emoji', () => EmojiFontService.instance.load()));
  unawaited(startService('history', DownloadHistory.initBox));
  unawaited(startService('resume', ResumeSession.load));
  unawaited(startService('sources', () async {
    final manager = SourceManager.instance;
    manager.addSources(manager.inbuiltSources);
    await manager.loadProviders(clearBeforeLoading: false);
  }));
  if (auth != null) {
    unawaited(startService('auth', auth.initialize, timeout: const Duration(seconds: 30)));
  } else if (!FirebaseBootstrap.supportsMobile) {
    await startService('desktop-login', () async {
      if (await _firebaseReady()) await FirebaseBootstrap.ensureSignedIn();
    });
    await startService('social', () => SocialService.instance.init());
    await startService('chat', _restoreNChat);
    unawaited(startService('media', () => MediaSession.instance.start(KumaAnime.navigatorKey, revealed)));
    unawaited(startService('inbox', _notifications.start));
  }
  await revealed;
  unawaited(startService('spatial-audio', () => SpatialAudioService.instance.init()));
  unawaited(startService('audio-effects', () => AudioFxService.instance.init()));
  unawaited(startService('watch-quota', () => WatchQuotaService.instance.init()));
  unawaited(startService('chat-usage', () => NChatUsage.instance.start()));
  unawaited(startService('downloads', () => NChatDownloads.instance.start()));
  unawaited(startService('tracking', () => ContentTracking.instance.start()));
  unawaited(startService('content-downloads', () => ContentDownloads.instance.start()));
  unawaited(startService('notifications', () => NotificationService().init(requestPermission: false)));
  if (auth != null) {
    unawaited(startService('app-icon', () => AppIconController.instance.start()));
    unawaited(startService('news', () => NewsNotificationService.instance.syncSubscription()));
    unawaited(startService('push', () => PushNotificationService.instance.start(onOpen: _notifications.open)));
  }
  if (FirebaseBootstrap.initialized) {
    unawaited(startService('badges', () => BadgeController.instance.start()));
    await startService('remote-flags', () => RemoteFlags.instance.init());
    unawaited(startService('subscription', () => SubscriptionAccess.instance.start()));
    unawaited(startService('referrals', () => ReferralService.instance.start()));
  }
}

Future<void> _restoreNChat() async {
  await Future.wait([
    NChatAccountService.instance.load(),
    ChatService.instance.loadPrefs(),
  ]);
  unawaited(RoomDelivery.instance.resume());
}

Future<ThemePreset> loadAndAssignSettings({bool Function()? isCurrent}) async {
  final (settings, preferences, preset) = await (
    Settings().getSettings(),
    UserPreferences.getUserPreferences(),
    getTheme(),
  ).wait;
  if (isCurrent != null && !isCurrent()) return preset;
  currentUserSettings = settings;
  userPreferences = preferences;
  appTheme = preset.resolve(
    settings,
    WidgetsBinding.instance.platformDispatcher.platformBrightness,
  );
  Logs.app.log('[STARTUP] Loaded settings and theme ${preset.label}');
  return preset;
}

class KumaAnime extends StatefulWidget {
  const KumaAnime({super.key});

  static final navigatorKey = GlobalKey<NavigatorState>();
  @override
  State<KumaAnime> createState() => _KumaAnimeState();
}

class _KumaAnimeState extends State<KumaAnime> with WidgetsBindingObserver {
  StreamSubscription<Uri>? _sub;
  String? _openingSpace;
  AccountLink? _accountLink;

  @override
  void initState() {
    super.initState();
    _listenDeepLinks();

    if (Platform.isAndroid || Platform.isIOS) {
      unawaited(startService('notification-listeners', () async {
        await AwesomeNotifications().setListeners(
          onActionReceivedMethod: NotificationController.onActionReceivedMethod,
        );
      }));
    }

    if (Platform.isAndroid && !kDebugMode) {
      SecurityInit.verified.addListener(_verificationChanged);
    }

    WidgetsBinding.instance.addObserver(this);
    _applyEdgeToEdge();
  }

  void _verificationChanged() {
    if (SecurityInit.isVerified) return;
    Logs.app.log('[SECURITY] Security verification failed');
    AppNotification.warning(
      'Security check failed. Some features may be restricted.',
    );
  }

  void _refreshAuthProfile() {
    final auth = KumaAnime.navigatorKey.currentContext?.read<AuthProvider?>();
    if (auth == null || auth.isAnonymous) return;
    unawaited(DailyLogin.instance.sync(auth));
    if (Platform.isAndroid) unawaited(auth.reloadProfile());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _applyEdgeToEdge();
        MessageNotifier.instance.start();
        final push = PushNotificationService.instance;
        unawaited(push.flushPendingOpen());
        unawaited(push.refreshRegistration());
        _refreshAuthProfile();
        final updates = UpdateController.instance;
        final overlay = KumaAnime.navigatorKey.currentState?.overlay;
        if (overlay != null && updates.checkDue && !updates.mandatory) {
          unawaited(showUpdatePrompts(overlay.context));
        }
        NChatSettings.instance.resume();
        if (ChatService.instance.available)
          unawaited(RoomDelivery.instance.resume());
      case AppLifecycleState.paused ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        MessageNotifier.instance.stop();
        if (state == AppLifecycleState.detached &&
            FirebaseBootstrap.supportsMobile)
          CallService.instance.stop();
      case AppLifecycleState.inactive:
        break;
    }
    super.didChangeAppLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    if (Platform.isAndroid && !kDebugMode)
      SecurityInit.verified.removeListener(_verificationChanged);
    super.dispose();
  }

  Future<void> _listenDeepLinks() async {
    final links = AppLinks();
    _sub = links.uriLinkStream.listen(_handleDeepLink);
    try {
      final uri = await links.getInitialLink();
      if (mounted && uri != null) _handleDeepLink(uri);
    } on PlatformException catch (error) {
      Logs.app.log('[DEEPLINK] Initial link unavailable: ${error.code}');
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _openAccountLink(AccountLink link) async {
    if (_accountLink == link || !FirebaseBootstrap.supportsMobile) return;
    _accountLink = link;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _accountLink != link) return;
      final nav = KumaAnime.navigatorKey.currentState;
      if (nav == null) return;
      final auth = context.read<AuthProvider?>();
      if (auth != null) await auth.initialize();
      if (!mounted || !nav.mounted || _accountLink != link) return;
      if (link.kind == NovaAccountLink.reset) {
        final login = await nav.push<bool>(MaterialPageRoute(builder: (context) =>
          NovaResetPasswordPage(token: link.token, onLogin: () => Navigator.pop(context, true)),
        ));
        if (login == true && mounted && nav.mounted && auth?.isLoggedIn != true) {
          unawaited(nav.pushAndRemoveUntil<bool>(MaterialPageRoute(builder: (_) => const SessionPage()), (route) => route.isFirst));
        }
        return;
      }
      final verified = await nav.push<bool>(MaterialPageRoute(builder: (_) => NovaVerifyLinkPage(token: link.token)));
      if (!mounted || verified != true || auth == null || VerificationRefresh.hasPendingView) return;
      final uid = auth.user?.uid;
      if (uid == null) return;
      final draft = await const RegistrationCheckpoints().challenge(uid);
      if (draft == null || !mounted || !nav.mounted || auth.user?.uid != uid ||
          VerificationRefresh.hasPendingView || (auth.isAnonymous && draft.key == null)) return;
      final completed = await nav.push<bool>(MaterialPageRoute(builder: (_) => SessionPage(
        startRegistration: true,
        resumeUid: auth.isLoggedIn ? uid : null,
        fromChat: draft.fromChat,
      )));
      if (completed == true && draft.fromChat && mounted && nav.mounted && auth.user?.uid == uid) {
        AndroidShell.shellKey.currentState?.select(AndroidTab.messages);
      }
    } finally {
      if (_accountLink == link) _accountLink = null;
    }
  }

  void _handleDeepLink(Uri uri) {
    final account = parseAccountLink(uri);
    if (account != null) {
      unawaited(_openAccountLink(account));
      return;
    }
    if (uri.scheme == 'https' &&
        uri.host == 'n.chat' &&
        uri.pathSegments.length == 2 &&
        uri.pathSegments.first == 'content' &&
        !uri.hasPort &&
        uri.userInfo.isEmpty) {
      final id = uri.pathSegments.last;
      if (RegExp(r'^[a-z0-9_-]+:[^\x00-\x1f]{1,512}$').hasMatch(id)) {
        final nav = KumaAnime.navigatorKey.currentState;
        if (nav != null)
          unawaited(
            nav.push<void>(
              MaterialPageRoute(builder: (_) => NovaContentDetailPage(id: id)),
            ),
          );
      }
      return;
    }
    final isProfile =
        uri.scheme == 'https' &&
        uri.host == 'n.chat' &&
        uri.pathSegments.firstOrNull == 'profile';
    if (isProfile || CallRooms.isLink(uri)) {
      unawaited(_openSocialLink(uri, isProfile));
      return;
    }
    if (uri.scheme == 'https' && uri.host == 'n.chat') {
      if (uri.pathSegments.firstOrNull == 'settings') {
        final nav = KumaAnime.navigatorKey.currentState;
        if (nav != null)
          unawaited(
            nav.push<void>(
              MaterialPageRoute(
                builder: (_) => AndroidMessagesPage(
                  onBack: () => nav.maybePop(),
                  workspaceBuilder: (_, _) =>
                      AndroidNChatSettingsPage(initialLink: uri),
                ),
              ),
            ),
          );
        return;
      }
      unawaited(_openInvite(uri.toString()));
      return;
    }
    if (uri.scheme != "kumaanime") return;
    switch (uri.host) {
      case 'info':
        final id = int.tryParse(uri.queryParameters['id'] ?? '');
        if (id == null) return;
        final navigator = KumaAnime.navigatorKey.currentState;
        if (navigator == null) {
          Logs.app.log('[DEEPLINK] Navigation failed for id: $id');
          return;
        }
        unawaited(
          navigator.push<void>(
            MaterialPageRoute(
              builder: (_) => AppWrapper(firstPage: Info(id: id)),
            ),
          ),
        );
      case 'ref':
        final code =
            uri.queryParameters['code'] ?? uri.pathSegments.firstOrNull ?? '';
        ReferralService.instance.rememberPendingCode(code).then((_) {
          final ctx = KumaAnime.navigatorKey.currentContext;
          if (mounted &&
              ctx != null &&
              ReferralService.normalizeCode(code) != null) {
            AppNotification.success(AppLocalizations.of(ctx).orbsCodeSaved);
          }
        });
      case 'chat' || 'join':
        unawaited(_openInvite(uri.toString()));
      case 'clan':
        final token = ClanInvite.parseToken(
          uri.queryParameters['invite'] ?? '',
        );
        final ctx = KumaAnime.navigatorKey.currentContext;
        if (token == null || ctx == null || !FirebaseBootstrap.supportsMobile)
          return;
        AndroidClanInvitePage.open(ctx, token);
      default:
        AppNotification.warning(
          'BAD-DEEPLINK: Host ${uri.host} not recognized!',
        );
    }
  }

  Future<void> _openSocialLink(Uri uri, bool profile) async {
    if (!FirebaseBootstrap.supportsMobile || _openingSpace == uri.toString())
      return;
    _openingSpace = uri.toString();
    try {
      await WidgetsBinding.instance.endOfFrame;
      final ctx = KumaAnime.navigatorKey.currentContext;
      if (!mounted || ctx == null || _openingSpace != uri.toString()) return;
      if (profile) {
        await openNovaProfileLink(ctx, uri);
      } else {
        await CallRooms.openLink(ctx, uri);
      }
    } finally {
      if (_openingSpace == uri.toString()) _openingSpace = null;
    }
  }

  Future<void> _openInvite(String invite) async {
    if (_openingSpace == invite || !FirebaseBootstrap.supportsMobile) return;
    _openingSpace = invite;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final ctx = KumaAnime.navigatorKey.currentContext;
      if (mounted && ctx != null && _openingSpace == invite)
        await openSpaceLink(ctx, invite);
    } finally {
      if (_openingSpace == invite) _openingSpace = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppProvider, int>((provider) => provider.appearanceRevision);
    final themeProvider = context.read<AppProvider>();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: themeProvider.isDark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: themeProvider.isDark
            ? Brightness.dark
            : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: themeProvider.isDark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: MaterialApp(
        title: appName,
        navigatorKey: KumaAnime.navigatorKey,
        locale: Locale(currentUserSettings?.locale ?? 'en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: themeProvider.materialTheme,
        themeAnimationDuration: Duration.zero,
        builder: (context, child) {
          final scale = (currentUserSettings?.textScale ?? 1.0).clamp(0.8, 1.4);
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              disableAnimations:
                  AppAnimations.reduce || media.disableAnimations,
              textScaler: scale == 1.0
                  ? media.textScaler
                  : TextScaler.linear(media.textScaler.scale(16) / 16 * scale),
            ),
            child: RepaintBoundary(
              key: ThemeTransition.boundaryKey,
              child: MaterialUiCompatibilityBridge(
                child: NChatProtection(
                  child: AppNotificationHost(
                    child: NovaBadgeUnlock(
                      child: NovaEventScope(
                        child: QuestCompletionListener(
                          child: FriendRequestListener(
                            navigatorKey: KumaAnime.navigatorKey,
                            child: CallSessionHost(
                              navigatorKey: KumaAnime.navigatorKey,
                              child: NChatPerformanceScope(
                                child: ResourceScope(child: child!),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        home: Platform.isAndroid
            ? AndroidShell(key: AndroidShell.shellKey)
            : Platform.isWindows || Platform.isLinux
            ? AppWrapper(firstPage: const MainNavigator())
            : const MainNavigator(),
        debugShowCheckedModeBanner: false,
      ),
    );
  }
}
