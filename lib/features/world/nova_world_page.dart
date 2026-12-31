import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart' show isLowBattery;
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/features/game/game.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/features/nova_world/bridge/nova_world_bridge.dart';
import 'package:kumaanime/features/nova_world/launcher/nova_world_launch.dart';
import 'package:kumaanime/features/nova_world/nova_world.dart';
import 'package:kumaanime/game/nova_world_session.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

class NovaWorldPage extends StatelessWidget {
  const NovaWorldPage({super.key});

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    if (!supported) {
      return const WorldFrame(
        child: _Cover(message: 'Nova World tersedia di Android dan iOS.'),
      );
    }
    final identity = context.select<AuthProvider?, (String?, bool, bool)?>(
      (auth) => auth == null
          ? null
          : (auth.user?.uid, auth.isAnonymous, auth.isRestoring),
    );
    if (identity == null && FirebaseBootstrap.initialized) {
      final auth = FirebaseAuth.instance;
      return StreamBuilder<User?>(
        stream: auth.authStateChanges(),
        initialData: auth.currentUser,
        builder: (context, snapshot) => _game(
          context,
          snapshot.data?.uid,
          snapshot.data?.isAnonymous ?? true,
        ),
      );
    }
    if (identity?.$3 == true) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        return const WorldFrame(
          child: SafeArea(
            child: _Cover(message: 'Memulihkan akun…', busy: true),
          ),
        );
      }
      return const GameViewport(
        child: WorldFrame(
          child: _Cover(message: 'Memulihkan akun…', busy: true),
        ),
      );
    }
    return _game(context, identity?.$1, identity?.$2 ?? true);
  }

  Widget _game(BuildContext context, String? uid, bool guest) {
    final reduced = AppAnimations.disabled(context);
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _AndroidEntry(uid: uid, guest: guest, reduced: reduced);
    }
    return _legacy(context, uid, guest, reduced);
  }

  static Widget _legacy(
    BuildContext context,
    String? uid,
    bool guest,
    bool reduced,
  ) {
    return _WorldResources(child: _session(context, uid, guest, reduced));
  }

  static Widget _session(
    BuildContext context,
    String? uid,
    bool guest,
    bool reduced,
  ) {
    final language = Localizations.localeOf(context).languageCode;
    return ChangeNotifierProvider(
      key: ValueKey((uid, guest)),
      create: (_) => NovaWorldSession(
        locale: language,
        uid: uid,
        guest: guest,
        reduced: reduced,
        saver: isLowBattery,
        sharePhoto: (bytes) => shareWorldPhoto(context, bytes),
        openGuild: () async {
          if (!context.mounted ||
              guest ||
              ModalRoute.isCurrentOf(context) != true)
            return;
          await NChatRoutes.push<void>(
            context,
            const AndroidClanPage(fromWorld: true),
          );
        },
      )..start(),
      child: _Game(uid),
    );
  }
}

// Only the Three.js engine needs these packs. Keep its viewport, audio lease
// and save/cloud session unopened while the resource manager is on screen.
class _WorldResources extends StatefulWidget {
  const _WorldResources({required this.child});
  final Widget child;

  @override
  State<_WorldResources> createState() => _WorldResourcesState();
}

class _WorldResourcesState extends State<_WorldResources> {
  bool _checking = true;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_prepare()));
  }

  Future<void> _prepare() async {
    if (!mounted) return;
    if (ModalRoute.isCurrentOf(context) != true ||
        AudioSessionManager.instance.inCall) {
      setState(() => _checking = false);
      return;
    }
    setState(() => _checking = true);
    final ready = await ensureWorldResources(context);
    if (!mounted) return;
    setState(() {
      _ready = ready;
      _checking = false;
    });
    if (!ready && ModalRoute.isCurrentOf(context) == true) {
      await Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    final strings = AppLocalizations.of(context);
    return WorldFrame(
      child: SafeArea(
        child: _Cover(
          message: !_checking && AudioSessionManager.instance.inCall
              ? strings.ncvBusy
              : 'Nova World',
          busy: _checking,
          actions: [
            if (!_checking) _Action(strings.retry, AppIcons.refresh, _prepare),
          ],
        ),
      ),
    );
  }
}

class _AndroidEntry extends StatefulWidget {
  const _AndroidEntry({
    required this.uid,
    required this.guest,
    required this.reduced,
  });

  final String? uid;
  final bool guest;
  final bool reduced;

  @override
  State<_AndroidEntry> createState() => _AndroidEntryState();
}

class _AndroidEntryState extends State<_AndroidEntry> {
  late Future<bool> _native = NovaWorldBridge.available();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _native,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return WorldFrame(
          child: SafeArea(
            child: _Cover(
              message: 'Nova World tidak dapat dibuka.',
              actions: [
                _Action('Coba lagi', AppIcons.refresh, () async {
                  setState(() => _native = NovaWorldBridge.available());
                }),
              ],
            ),
          ),
        );
      }
      if (!snapshot.hasData) {
        return const WorldFrame(
          child: SafeArea(
            child: _Cover(message: 'Membuka Nova World…', busy: true),
          ),
        );
      }
      if (snapshot.data != true) {
        return NovaWorldPage._legacy(
          context,
          widget.uid,
          widget.guest,
          widget.reduced,
        );
      }
      return _NativeGame(
        uid: widget.uid,
        guest: widget.guest,
        reduced: widget.reduced,
      );
    },
  );
}

class _NativeGame extends StatefulWidget {
  const _NativeGame({
    required this.uid,
    required this.guest,
    required this.reduced,
  });

  final String? uid;
  final bool guest;
  final bool reduced;

  @override
  State<_NativeGame> createState() => _NativeGameState();
}

class _NativeGameState extends State<_NativeGame> {
  NovaWorldBridge? _bridge;
  StreamSubscription<User?>? _auth;
  String? _error;
  bool _closing = false;
  bool _loaded = false;
  final _summary = NovaJourneySummary();

  @override
  void initState() {
    super.initState();
    if (FirebaseBootstrap.initialized) {
      // Flutter may not draw another frame while the game owns the display.
      _auth = FirebaseAuth.instance.userChanges().listen((user) {
        if (user?.uid != widget.uid ||
            (user?.isAnonymous ?? true) != widget.guest) {
          _accountChanged();
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void didUpdateWidget(_NativeGame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.guest != widget.guest) {
      _accountChanged();
    }
  }

  void _accountChanged() {
    if (!mounted || _closing) return;
    _closing = true;
    unawaited(_bridge?.close());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive)
        Navigator.of(context).removeRoute(route);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _start() async {
    if (!mounted || _closing || _bridge != null) return;
    final launch = NovaWorldLaunch(
      uid: widget.uid,
      guest: widget.guest,
      reduced: widget.reduced,
      saver: isLowBattery,
    );
    final bridge = NovaWorldBridge(
      player: launch.guest
          ? null
          : (uid: launch.uid!, locale: Localizations.localeOf(context).languageCode),
      sharePhoto: (bytes) => shareWorldPhoto(context, bytes),
      refreshToken: () => launch.token(refresh: true),
      onSummary: _summary.update,
      onLoaded: () {
        if (mounted && !_closing) setState(() => _loaded = true);
      },
    );
    setState(() {
      _error = null;
      _bridge = bridge;
      _loaded = false;
    });
    try {
      final boot = await launch.prepare();
      if (!mounted || _closing) return;
      if (!launch.current) {
        _accountChanged();
        return;
      }
      if (!launch.guest && launch.server.isNotEmpty && boot['token'] == '') {
        throw PlatformException(
          code: 'auth',
          message: 'Akun Nova belum dapat diverifikasi. Periksa koneksi dan coba lagi.',
        );
      }
      final logout = await openNovaWorldWithAudio(
        close: bridge.close,
        open: () async {
          if (!mounted || _closing) return false;
          if (!launch.current) {
            _accountChanged();
            return false;
          }
          if (ModalRoute.isCurrentOf(context) != true ||
              WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
            throw PlatformException(
              code: 'inactive',
              message: 'Siap membuka Nova World.',
            );
          }
          return bridge.open(boot);
        },
      );
      if (!mounted || _closing) return;
      if (logout == null) {
        throw PlatformException(code: 'busy', message: AppLocalizations.of(context).ncvBusy);
      }
      _closing = true;
      await _leaveWorld(
        context,
        launch.uid,
        logout && !launch.guest && launch.current,
      );
    } on Exception catch (error) {
      if (!mounted || _closing) return;
      setState(() {
        _bridge = null;
        _error = error is PlatformException && error.message != null
            ? error.message
            : 'Jurnal tidak dapat dibuka. Periksa penyimpanan dan coba lagi.';
      });
    }
  }

  @override
  void dispose() {
    _closing = true;
    unawaited(_auth?.cancel());
    unawaited(_bridge?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorldFrame(
    child: SafeArea(
      child: _Cover(
        message:
            _error ?? (_loaded ? 'Kembali ke Nova…' : 'Membuka Nova World…'),
        busy: _error == null,
        detail: _error == null ? null : _summary.description,
        actions: [
          if (_error != null) _Action('Coba lagi', AppIcons.refresh, _start),
        ],
      ),
    ),
  );
}

Future<void> _leaveWorld(
  BuildContext context,
  String? uid,
  bool signOut,
) async {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final auth = context.read<AuthProvider?>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (route.isCurrent) {
    Navigator.of(context).pop();
  } else {
    Navigator.of(context).removeRoute(route);
  }
  if (!signOut || uid == null) return;
  try {
    if (auth != null) {
      if (auth.user?.uid == uid) await auth.logout();
    } else if (FirebaseBootstrap.initialized &&
        FirebaseAuth.instance.currentUser?.uid == uid) {
      await NChatSessionClient.instance.leave(uid);
      await NChatSessionClient.instance.signOut(uid);
    }
  } on Exception {
    if (messenger != null && messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Perjalanan tersimpan. Gagal keluar akun Nova.'),
        ),
      );
    }
  }
}

class _Game extends StatefulWidget {
  const _Game(this.uid);
  final String? uid;

  @override
  State<_Game> createState() => _GameState();
}

class _GameState extends State<_Game> {
  bool _closing = false;

  Future<void> _leave(bool signOut) async {
    if (_closing || !mounted || ModalRoute.isCurrentOf(context) != true) return;
    _closing = true;
    await _leaveWorld(context, widget.uid, signOut);
  }

  @override
  Widget build(BuildContext context) {
    final game = context.watch<NovaWorldSession>();
    final phase = game.phase;
    final view = game.view;
    if (phase == WorldPhase.closed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_leave(game.logoutOnExit));
      });
    }
    return PopScope(
      canPop: phase != WorldPhase.playing && phase != WorldPhase.saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && phase == WorldPhase.playing) game.back();
      },
      child: GameViewport(
        active: phase != WorldPhase.failed,
        onForeground: game.setForeground,
        onInsets: game.setViewportInsets,
        onWindowFailure: game.windowUnavailable,
        child: WorldFrame(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (view != null)
                ExcludeSemantics(
                  excluding: phase != WorldPhase.playing,
                  // Texture-layer composition can repeat stale tiles over a WebGL canvas.
                  child: view.platform is AndroidWebViewController
                      ? WebViewWidget.fromPlatformCreationParams(
                          key: ObjectKey(view),
                          params: AndroidWebViewWidgetCreationParams(
                            controller: view.platform,
                            displayWithHybridComposition: true,
                          ),
                        )
                      : WebViewWidget(key: ObjectKey(view), controller: view),
                ),
              if (phase != WorldPhase.playing)
                SafeArea(
                  child: _Cover(
                    message: game.audioBusy
                        ? AppLocalizations.of(context).ncvBusy
                        : game.message,
                    progress: game.bootProgress,
                    busy:
                        phase == WorldPhase.loading ||
                        phase == WorldPhase.saving,
                    allowExit:
                        phase != WorldPhase.saving &&
                        phase != WorldPhase.closed,
                    detail: game.audioBusy ? null : game.saveStatus,
                    actions: switch (phase) {
                      WorldPhase.failed => [
                        _Action(
                          AppLocalizations.of(context).retry,
                          AppIcons.refresh,
                          () async {
                            if (await ensureWorldResources(context) && mounted) {
                              await game.start();
                            }
                          },
                        ),
                        if (!game.audioBusy)
                          _Action(
                            AppLocalizations.of(context).updateResources,
                            AppIcons.database,
                            () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const UpdateCenterPage(worldOnly: true),
                              ),
                            ),
                            secondary: true,
                          ),
                      ],
                      WorldPhase.saveFailed => [
                        _Action(
                          'Simpan lagi',
                          AppIcons.database,
                          game.retrySave,
                        ),
                      ],
                      WorldPhase.conflict => [
                        _Action(
                          'Pakai simpanan cloud',
                          AppIcons.cloudServer,
                          () => game.resolve(useCloud: true),
                        ),
                        _Action(
                          'Pakai simpanan perangkat',
                          AppIcons.smartPhone01,
                          () => game.resolve(useCloud: false),
                          secondary: true,
                        ),
                      ],
                      _ => const [],
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.message,
    this.detail,
    this.progress,
    this.busy = false,
    this.allowExit = true,
    this.actions = const [],
  });

  final String message;
  final String? detail;
  final double? progress;
  final bool busy;
  final bool allowExit;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(0, -0.55),
        radius: 1.05,
        colors: [WorldPalette.dusk, WorldPalette.night],
      ),
    ),
    child: Column(
      children: [
        if (allowExit)
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: AppLocalizations.of(context).stateGoBack,
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const AppIcon(
                AppIcons.arrowLeft01,
                size: 24,
                color: WorldPalette.gold,
              ),
            ),
          ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 44,
                          child: Divider(color: WorldPalette.gold),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: AppIcon(
                            AppIcons.sparkles,
                            size: 28,
                            color: WorldPalette.gold,
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Divider(color: WorldPalette.gold),
                        ),
                      ],
                    ),
                    const Text(
                      'Nova World',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'PlayfairDisplay',
                        fontSize: 36,
                        color: WorldPalette.gold,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'NunitoSans',
                          fontSize: 16,
                          color: WorldPalette.ivory,
                          height: 1.45,
                        ),
                      ),
                    ),
                    if (busy &&
                        (progress != null || !AppAnimations.disabled(context)))
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: SizedBox(
                          width: 164,
                          child: LinearProgressIndicator(
                            value: progress,
                            color: WorldPalette.cyan,
                            backgroundColor: Color(0xff315463),
                            minHeight: 3,
                          ),
                        ),
                      ),
                    if (detail != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        detail!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: WorldPalette.pale,
                        ),
                      ),
                    ],
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: actions,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.icon, this.action, {this.secondary = false});
  final String label;
  final HugeIconData icon;
  final Future<void> Function() action;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final foreground = secondary ? WorldPalette.cyan : WorldPalette.night;
    return FilledButton.icon(
      onPressed: () => unawaited(action()),
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: foreground,
        backgroundColor: secondary ? WorldPalette.night : WorldPalette.cyan,
        side: const BorderSide(color: WorldPalette.cyan),
      ),
      icon: AppIcon(icon, size: 20, color: foreground),
      label: Text(label, textAlign: TextAlign.center),
    );
  }
}
