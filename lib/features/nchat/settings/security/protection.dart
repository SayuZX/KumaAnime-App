import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/database/nova_store.dart' show NovaStore;
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'device_protection.dart';
import 'session_client.dart';

class NChatProtection extends StatefulWidget {
  const NChatProtection({super.key, required this.child});
  final Widget child;

  @override
  State<NChatProtection> createState() => _NChatProtectionState();
}

class _NChatProtectionState extends State<NChatProtection>
    with WidgetsBindingObserver {
  final _client = NChatSessionClient.instance;
  final _guard = DeviceProtection.instance;
  final _settings = NChatSettings.instance;
  final _prefs = NChatPrefsService.instance;
  StreamSubscription<User?>? _subscription;
  StreamSubscription<String>? _denials;
  Timer? _heartbeat;
  String? _bound;
  late ({bool large, bool bold, bool contrast, bool reduce}) _accessibility;
  bool _initialized = false;
  var _active = true;

  ({bool large, bool bold, bool contrast, bool reduce}) _read() => (
    large: _settings.flag('largeText'),
    bold: _settings.flag('boldText'),
    contrast: _settings.flag('highContrast'),
    reduce:
        _settings.flag('disableAnimations') || _prefs.prefs.reduceChatMotion,
  );

  void _changed() {
    _observeAuth();
    final next = _read();
    if (next != _accessibility) setState(() => _accessibility = next);
  }

  @override
  void initState() {
    super.initState();
    _accessibility = _read();
    _prefs.addListener(_changed);
    _settings.addListener(_changed);
    SocialService.instance.profileNotifier.addListener(_observeAuth);
    WidgetsBinding.instance.addObserver(this);
    _observeAuth();
  }

  void _observeAuth() {
    if (!FirebaseBootstrap.initialized || _subscription != null) return;
    _denials = NovaStore.instance.accessDenied.listen((uid) {
      if (_active && uid == _client.owner) unawaited(_client.refresh());
    });
    _subscription = FirebaseAuth.instance.userChanges().listen(
      (_) => _bind(),
      onError: (Object _) => _bind(),
    );
    unawaited(_bind());
  }

  Future<void> _bind() async {
    final uid = _client.owner;
    if (_initialized && _bound == uid) return;
    _initialized = true;
    _bound = uid;
    _heartbeat?.cancel();
    _client.signedIn();
    await _guard.bind(uid);
    if (!mounted || uid == null || _bound != uid) return;
    _heartbeat = Timer.periodic(const Duration(minutes: 5), (_) {
      if (_active) unawaited(_client.refresh());
    });
    await _client.refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    _guard.background(!_active);
    if (_active) {
      _observeAuth();
      if (_guard.failed) {
        unawaited(_guard.retry());
      } else {
        unawaited(_client.refresh());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    _subscription?.cancel();
    _denials?.cancel();
    _prefs.removeListener(_changed);
    _settings.removeListener(_changed);
    SocialService.instance.profileNotifier.removeListener(_observeAuth);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final flags = _accessibility;
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || flags.reduce,
        boldText: media.boldText || flags.bold,
        highContrast: media.highContrast || flags.contrast,
        textScaler: flags.large
            ? media.textScaler.clamp(minScaleFactor: 1.2)
            : media.textScaler,
      ),
      child: _ProtectionLayer(chat: false, child: widget.child),
    );
  }
}

class NChatLockGate extends StatefulWidget {
  const NChatLockGate({super.key, required this.child});
  final Widget child;

  @override
  State<NChatLockGate> createState() => _NChatLockGateState();
}

class _NChatLockGateState extends State<NChatLockGate> {
  @override
  void dispose() {
    DeviceProtection.instance.closeChat();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _ProtectionLayer(chat: true, child: widget.child);
}

class _ProtectionLayer extends StatelessWidget {
  const _ProtectionLayer({required this.chat, required this.child});
  final bool chat;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final guard = DeviceProtection.instance;
    return ListenableBuilder(
      listenable: guard,
      child: child,
      builder: (context, content) {
        final hidden =
            guard.obscured || !guard.ready || guard.locked(chat: chat);
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: hidden,
              child: ExcludeSemantics(
                excluding: hidden,
                child: IgnorePointer(
                  ignoring: hidden,
                  child: TickerMode(enabled: !hidden, child: content!),
                ),
              ),
            ),
            if (hidden) _LockScreen(chat: chat),
          ],
        );
      },
    );
  }
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.chat});
  final bool chat;
  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  bool _failed = false;
  @override
  Widget build(BuildContext context) {
    final guard = DeviceProtection.instance;
    final loc = AppLocalizations.of(context);
    final title = widget.chat ? loc.ahChatLock : loc.ahAppLock;
    return Material(
      color: context.appColors.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.cardInsetsRoomy,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  AppIcons.shieldKey,
                  size: AppIconSize.illustration,
                  color: context.appColors.accent,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(title, style: AppTypography.title),
                if (_failed || guard.failed)
                  Padding(
                    padding: AppSpacing.cardInsets,
                    child: Text(
                      guard.failed ? loc.ahLockError : loc.ahVerifyDeviceError,
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SizedBox(height: AppSpacing.lg),
                if (guard.failed)
                  FilledButton(onPressed: guard.retry, child: Text(loc.retry))
                else if (guard.ready && !guard.obscured)
                  FilledButton(
                    onPressed: guard.prompting
                        ? null
                        : () async {
                            final ok = await guard.verify(
                              loc.ahVerifyDevice,
                              unlock: true,
                              chat: widget.chat,
                            );
                            if (mounted) setState(() => _failed = !ok);
                          },
                    child: Text(loc.ahUnlock),
                  )
                else if (!guard.obscured)
                  const AppLoading(),
                if (!widget.chat &&
                    (guard.failed || _failed) &&
                    !guard.obscured)
                  TextButton(
                    onPressed: () async {
                      final user = FirebaseAuth.instance.currentUser;
                      if (user == null) return;
                      try {
                        await NChatSessionClient.instance.leave(user.uid);
                        if (FirebaseAuth.instance.currentUser?.uid == user.uid)
                          await NChatSessionClient.instance.signOut(user.uid);
                      } on FirebaseAuthException {
                        if (mounted) setState(() => _failed = true);
                      }
                    },
                    child: Text(loc.ncLogOut),
                  ),
                if (widget.chat && guard.ready && !guard.obscured)
                  TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(loc.ncCancel),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
