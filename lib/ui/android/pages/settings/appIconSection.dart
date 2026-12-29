import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/launcherIconService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';

class AppIconSection extends StatefulWidget {
  const AppIconSection({super.key});

  @override
  State<AppIconSection> createState() => _AppIconSectionState();
}

class _AppIconSectionState extends State<AppIconSection>
    with WidgetsBindingObserver {
  final _service = LauncherIconService.instance;
  String _current = 'default';
  String? _applyingId;
  String? _loadError;
  bool _loading = true;
  bool _checking = false;
  bool get _applying => _applyingId != null;
  bool? _access;
  bool _accessError = false;
  StreamSubscription<User?>? _authSubscription;
  String? _identityKey;
  int _accessRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_loading &&
        !_applying &&
        _loadError == null) {
      _refreshAccess();
    }
  }

  Future<void> _load() async {
    if (!LauncherIconService.supported) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final current = await _service.selection();
      if (!mounted) return;
      setState(() {
        _current = current;
        _loading = false;
      });
      await _refreshAccess();
    } on MissingPluginException {
      if (mounted)
        setState(() {
          _loading = false;
          _loadError = 'native_required';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _loadError = 'unavailable';
        });
    }
  }

  void _watchIdentity() {
    if (!mounted || _authSubscription != null || Firebase.apps.isEmpty) return;
    final current = FirebaseAuth.instance.currentUser;
    _identityKey = '${current?.uid}:${current?.isAnonymous}';
    _authSubscription = FirebaseAuth.instance.userChanges().listen((user) {
      final key = '${user?.uid}:${user?.isAnonymous}';
      if (!mounted || key == _identityKey) return;
      _identityKey = key;
      setState(() => _access = null);
      _refreshAccess(force: true);
    });
  }

  Future<void> _refreshAccess({bool force = false}) async {
    if ((_checking && !force) || !LauncherIconService.supported) return;
    final request = ++_accessRequest;
    setState(() {
      _checking = true;
      _accessError = false;
    });
    try {
      final access = await _service.canCustomize();
      _watchIdentity();
      if (mounted && request == _accessRequest) {
        setState(() => _access = access);
      }
    } catch (_) {
      _watchIdentity();
      if (mounted && request == _accessRequest) {
        setState(() {
          _access = null;
          _accessError = true;
        });
      }
    } finally {
      if (mounted && request == _accessRequest) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _subscribe() async {
    await MonetizationRoutes.open(context, MonetizationRoutes.subscription);
    if (mounted) await _refreshAccess();
  }

  Future<void> _apply(String requested) async {
    if (_applying || _current == requested) return;
    setState(() => _applyingId = requested);
    try {
      final applied = await _service.apply(requested);
      if (!mounted) return;
      setState(() => _current = applied);
      AppNotification.success(AppLocalizations.of(context).appIconChanged);
    } on PlatformException catch (error) {
      if (!mounted) return;
      final loc = AppLocalizations.of(context);
      final message = switch (error.code) {
        'subscription_required' => loc.appIconSubscriberOnly,
        'entitlement_unavailable' => loc.appIconVerifyFailed,
        _ => loc.appIconApplyFailed,
      };
      if (error.code == 'subscription_required') {
        setState(() => _access = false);
      } else if (error.code == 'entitlement_unavailable') {
        setState(() {
          _access = null;
          _accessError = true;
        });
      }
      AppNotification.error(message);
    } on MissingPluginException {
      if (mounted) {
        AppNotification.error(AppLocalizations.of(context).appIconNativeRequired);
      }
    } catch (_) {
      if (mounted) {
        AppNotification.error(AppLocalizations.of(context).appIconApplyFailed);
      }
    } finally {
      if (mounted) setState(() => _applyingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!LauncherIconService.supported) return const SizedBox.shrink();
    if (_loading) {
      return FluentTileGroup(children: [
        FluentTile(
          title: loc.appIconChecking,
          leading: SizedBox(
            width: 20,
            height: 20,
            child: AppLoading(),
          ),
        ),
      ]);
    }
    if (_loadError != null) {
      return FluentTileGroup(children: [
        FluentTile(
          title: _loadError == 'native_required'
              ? loc.appIconNativeRequired
              : loc.appIconLoadFailed,
          trailing: Semantics(
            label: loc.retry,
            child: AppIcon(
              AppIcons.refresh,
              size: AppIconSize.md,
              color: context.appColors.accent,
            ),
          ),
          onTap: _load,
        ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentTileGroup(children: [
          for (final icon in LauncherIconService.icons)
            _IconChoice(
              icon: icon,
              applied: icon.id == _current,
              applying: icon.id == _applyingId,
              locked: !icon.isDefault && _access == false && !_checking,
              onTap: _applying ||
                      (!icon.isDefault && (_checking || _access == null))
                  ? null
                  : !icon.isDefault && _access == false
                      ? _subscribe
                      : () => _apply(icon.id),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: _accessNotice(loc),
        ),
      ],
    );
  }

  Widget _accessNotice(AppLocalizations loc) {
    if (_applying) return AppHelperText(loc.appIconApplying);
    if (_checking) return AppHelperText(loc.appIconChecking);
    if (_accessError || _access == null) {
      return AppHelperText(
        loc.appIconVerifyFailed,
        linkLabel: loc.retry,
        onLink: _refreshAccess,
      );
    }
    if (_access == true) return AppHelperText(loc.appIconSubscriberActive);
    return AppHelperText(
      loc.appIconSubscriberOnly,
      linkLabel: loc.appIconSubscribe,
      onLink: _subscribe,
    );
  }
}

class _IconArtwork extends StatelessWidget {
  final LauncherIconOption icon;
  final double size;

  const _IconArtwork({required this.icon, required this.size});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset(icon.asset,
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                .ceil()
                .clamp(1, 1024)
                .toInt(),
            excludeFromSemantics: true,
            filterQuality: FilterQuality.high),
      );
}

class _IconChoice extends StatelessWidget {
  final LauncherIconOption icon;
  final bool applied;
  final bool applying;
  final bool locked;
  final VoidCallback? onTap;

  const _IconChoice({
    required this.icon,
    required this.applied,
    required this.applying,
    required this.locked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Semantics(
      selected: applied,
      value: applied ? loc.appIconApplied : null,
      inMutuallyExclusiveGroup: true,
      child: FluentTile(
        leading: _IconArtwork(icon: icon, size: 36),
        title: icon.isDefault ? loc.appIconDefault : icon.name,
        enabled: onTap != null || applied || applying,
        onTap: onTap,
        trailing: applying
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.accent,
                  semanticsLabel: loc.appIconApplying,
                ),
              )
            : locked && !applied
                ? Semantics(
                    label: loc.appIconLocked,
                    child: AppIcon(
                      AppIcons.squareLock02,
                      size: AppIconSize.md,
                      color: palette.textSub,
                    ),
                  )
                : AppRadioIndicator(selected: applied),
      ),
    );
  }
}
