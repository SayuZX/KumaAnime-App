import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/buttons/app_button.dart';
import 'package:kumaanime/core/ui/feedback/app_loading.dart';
import 'package:kumaanime/core/ui/inputs/app_text_field.dart';
import 'package:kumaanime/core/ui/surfaces/app_surface.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

AnimationStyle _dialogMotion(BuildContext context) =>
    AppAnimations.reduce || MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : AnimationStyle(
        duration: AppAnimations.normal,
        reverseDuration: AppAnimations.fast,
      );

class AppDialog {
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    String? body,
    required String confirmLabel,
    String? cancelLabel,
    bool danger = false,
  }) async {
    final result = await confirmWithOption(
      context,
      title: title,
      body: body,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      danger: danger,
    );
    return result.confirmed;
  }

  /// The global confirm dialog with an extra checkbox row (e.g. "Also delete
  /// for X"). Returns whether the user confirmed and the checkbox state;
  /// dismissing counts as not confirmed. Pass null [optionLabel] to hide the
  /// checkbox entirely.
  static Future<({bool confirmed, bool option})> confirmWithOption(
    BuildContext context, {
    required String title,
    String? body,
    required String confirmLabel,
    String? cancelLabel,
    String? optionLabel,
    bool danger = false,
  }) async {
    bool option = false;
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: context.appColors.scrim,
      animationStyle: _dialogMotion(context),
      builder: (ctx) => _GlobalConfirmDialog(
        title: title,
        body: body,
        cancelLabel:
            cancelLabel ?? MaterialLocalizations.of(ctx).cancelButtonLabel,
        confirmLabel: confirmLabel,
        danger: danger,
        optionLabel: optionLabel,
        onOptionChanged: (value) => option = value,
        onCancel: () => Navigator.of(ctx).pop(false),
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );
    return (confirmed: res == true, option: option);
  }

  /// Blocking progress dialog. Call [dismissLoading] when the work finishes.
  static void loading(BuildContext context, {String? label}) {
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierColor: context.appColors.scrim,
      animationStyle: _dialogMotion(context),
      builder: (ctx) => _LoadingDialog(label: label),
    );
  }

  static void dismissLoading(BuildContext context) {
    final nav = Navigator.of(context, rootNavigator: true);
    if (nav.canPop()) nav.pop();
  }

  static Future<String?> input(
    BuildContext context, {
    required String title,
    String? hint,
    String? initial,
    required String confirmLabel,
    int maxLines = 1,
  }) async {
    final controller = TextEditingController(text: initial);
    final res = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierColor: context.appColors.scrim,
      animationStyle: _dialogMotion(context),
      builder: (ctx) => _GlobalInputDialog(
        title: title,
        hint: hint,
        controller: controller,
        maxLines: maxLines,
        cancelLabel: MaterialLocalizations.of(ctx).cancelButtonLabel,
        confirmLabel: confirmLabel,
        onCancel: () => Navigator.of(ctx).pop(),
        onConfirm: () => Navigator.of(ctx).pop(controller.text.trim()),
      ),
    );
    return res;
  }
}

class _GlobalInputDialog extends StatefulWidget {
  final String title;
  final String? hint;
  final TextEditingController controller;
  final int maxLines;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const _GlobalInputDialog({
    required this.title,
    required this.hint,
    required this.controller,
    required this.maxLines,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<_GlobalInputDialog> createState() => _GlobalInputDialogState();
}

class _GlobalInputDialogState extends State<_GlobalInputDialog> {
  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _DialogBody(
      title: widget.title,
      cancelLabel: widget.cancelLabel,
      confirmLabel: widget.confirmLabel,
      onCancel: widget.onCancel,
      onConfirm: widget.onConfirm,
      children: [
        AppTextField(
          controller: widget.controller,
          autofocus: true,
          maxLines: widget.maxLines,
          maxLength: 64,
          hint: widget.hint ?? '',
        ),
      ],
    );
  }
}

class _GlobalConfirmDialog extends StatefulWidget {
  final String title;
  final String? body;
  final String cancelLabel;
  final String confirmLabel;
  final bool danger;
  final String? optionLabel;
  final ValueChanged<bool>? onOptionChanged;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const _GlobalConfirmDialog({
    required this.title,
    required this.body,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.danger,
    this.optionLabel,
    this.onOptionChanged,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<_GlobalConfirmDialog> createState() => _GlobalConfirmDialogState();
}

class _GlobalConfirmDialogState extends State<_GlobalConfirmDialog> {
  bool _option = false;

  void _setOption(bool value) {
    setState(() => _option = value);
    widget.onOptionChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final body = widget.body;
    final optionLabel = widget.optionLabel;
    return _DialogBody(
      title: widget.title,
      cancelLabel: widget.cancelLabel,
      confirmLabel: widget.confirmLabel,
      danger: widget.danger,
      onCancel: widget.onCancel,
      onConfirm: widget.onConfirm,
      children: [
        if (body != null && body.trim().isNotEmpty)
          Text(body, style: context.appColors.typography.bodySub),
        if (optionLabel != null && optionLabel.trim().isNotEmpty)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _option,
            onChanged: (value) => _setOption(value ?? false),
            activeColor: context.appColors.accent,
            checkColor: context.appColors.onAccent,
            title: Text(optionLabel, style: context.appColors.typography.body),
          ),
      ],
    );
  }
}

class _DialogBody extends StatelessWidget {
  const _DialogBody({
    required this.title,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    required this.children,
    this.danger = false,
  });

  final String title;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final List<Widget> children;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(AppSpacing.xxl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: AppSurface(
          radius: AppRadius.xl,
          shadowLevel: 2,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: context.appColors.typography.title),
                ),
                if (children.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  ...children,
                ],
                const SizedBox(height: AppSpacing.xxl),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: AppSpacing.sm,
                  overflowSpacing: AppSpacing.sm,
                  children: [
                    AppButton.text(label: cancelLabel, onPressed: onCancel),
                    AppButton(
                      label: confirmLabel,
                      variant: danger
                          ? AppButtonVariant.danger
                          : AppButtonVariant.primary,
                      onPressed: onConfirm,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingDialog extends StatelessWidget {
  const _LoadingDialog({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context).removeViewInsets(removeBottom: true);
    return PopScope(
      canPop: false,
      child: MediaQuery(
        data: media,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: SizedBox(
                width: double.infinity,
                child: AppSurface(
                  radius: AppRadius.xl,
                  shadowLevel: 2,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 18,
                  ),
                  child: label == null
                      ? const Center(child: AppLoading(size: 36))
                      : Row(
                          children: [
                            const AppLoading(size: 36),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text(
                                label!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: context.appColors.typography.bodyStrong
                                    .copyWith(height: 1.25),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
