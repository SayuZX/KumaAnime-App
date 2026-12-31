import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/app_icon_controller.dart';
import '../models/app_icon_model.dart';
import '../widgets/app_icon_grid.dart';
import '../widgets/homescreen_preview.dart';

class AppIconSettingsPage extends StatefulWidget {
  const AppIconSettingsPage({super.key, this.controller});

  final AppIconController? controller;

  @override
  State<AppIconSettingsPage> createState() => _AppIconSettingsPageState();
}

class _AppIconSettingsPageState extends State<AppIconSettingsPage> {
  AppIconController get _controller =>
      widget.controller ?? AppIconController.instance;
  String? _previewId;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    _controller.open();
  }

  @override
  void didUpdateWidget(AppIconSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.controller ?? AppIconController.instance;
    if (previous != _controller) {
      previous.close();
      _previewId = null;
      _restoring = false;
      _controller.open();
    }
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  void _preview(AppIconModel icon) {
    if (icon.id == (_previewId ?? _controller.currentId)) return;
    if (!AppAnimations.disabled(context) &&
        currentUserSettings?.hapticFeedback != false) {
      HapticFeedback.selectionClick();
    }
    setState(() {
      _previewId = icon.id == _controller.currentId ? null : icon.id;
    });
  }

  Future<void> _subscribe() async {
    await MonetizationRoutes.open<void>(
      context,
      MonetizationRoutes.subscription,
    );
    if (mounted) await _controller.refresh();
  }

  Future<void> _apply(AppIconModel icon, {bool restore = false}) async {
    final controller = _controller;
    _restoring = restore;
    await controller.apply(icon.id);
    if (!mounted || controller != _controller) return;
    _restoring = false;
    if (controller.currentId == icon.id && _previewId != null) {
      setState(() => _previewId = null);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsDetail(
    title: AppLocalizations.of(context).appIconTitle,
    children: [
      Padding(
        padding: EdgeInsets.symmetric(
          horizontal: NovaResponsive.screenPadding(context),
          vertical: AppSpacing.md,
        ),
        child: ListenableBuilder(listenable: _controller, builder: _content),
      ),
    ],
  );

  Widget _content(BuildContext context, Widget? child) {
    final controller = _controller;
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final icons = controller.icons;
    final error = controller.errorCode;
    final unavailable = error == 'entitlement_unavailable';
    if (icons.isEmpty && controller.loading) {
      return Semantics(
        liveRegion: true,
        child: Column(
          spacing: AppSpacing.md,
          children: [
            const AppLoading(),
            Text(l.appIconChecking, style: colors.typography.bodySub),
          ],
        ),
      );
    }
    if (icons.isEmpty || (error != null && !unavailable)) {
      final unsupported = error == 'unsupported';
      return NovaFeedback(
        error: true,
        message: switch (error) {
          'unsupported' => l.appIconUnsupported,
          'missing_plugin' => l.appIconNativeRequired,
          _ => l.appIconLoadFailed,
        },
        busy: controller.loading,
        actionLabel: unsupported ? null : l.retry,
        actionIcon: AppIcons.refresh,
        onAction: unsupported ? null : controller.refresh,
      );
    }

    final original = icons.firstWhere((icon) => icon.isDefault);
    final currentId = controller.currentId;
    final icon = icons.firstWhere(
      (icon) => icon.id == (_previewId ?? currentId),
      orElse: () => original,
    );
    final premium = controller.active && !unavailable;
    final locked = icon.requiresPremium && !premium;
    final busy = controller.applying || controller.loading;
    final applying = controller.applying && !_restoring;
    final restoring = controller.applying && _restoring;
    final subscribe = locked && !unavailable && !busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomescreenPreview(icon: icon),
        const SizedBox(height: AppSpacing.md),
        AppSwap(
          child: Text(
            icon.theme,
            key: ValueKey(icon.id),
            style: colors.typography.subtitle,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppIconGrid(
          icons: icons,
          currentId: currentId,
          previewId: icon.id,
          premium: premium,
          onPreview: controller.applying ? null : _preview,
        ),
        const SizedBox(height: AppSpacing.md),
        if (unavailable && !controller.loading)
          NovaFeedback(
            message: l.appIconVerifyFailed,
            error: true,
            compact: true,
            actionLabel: l.retry,
            actionIcon: AppIcons.refresh,
            onAction: controller.applying ? null : controller.refresh,
          )
        else
          Text(
            controller.loading
                ? l.appIconChecking
                : premium
                ? l.appIconSubscriberActive
                : l.appIconSubscriberOnly,
            style: colors.typography.bodySub,
            textAlign: TextAlign.center,
          ),
        const SizedBox(height: AppSpacing.lg),
        AppButton.primary(
          key: const ValueKey('apply-icon'),
          expand: true,
          loading: applying,
          label: applying
              ? l.appIconApplying
              : subscribe
              ? l.appIconSubscribe
              : l.appIconApply,
          icon: subscribe ? AppIcons.crown : null,
          onPressed: subscribe
              ? _subscribe
              : busy || locked || icon.id == currentId
              ? null
              : () => _apply(icon),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton.text(
          key: const ValueKey('restore-icon'),
          expand: true,
          label: restoring ? l.appIconApplying : l.appIconRestore,
          loading: restoring,
          onPressed: busy || original.id == currentId
              ? null
              : () => _apply(original, restore: true),
        ),
      ],
    );
  }
}
