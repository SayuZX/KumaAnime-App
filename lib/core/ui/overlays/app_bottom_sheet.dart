import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

class AppBottomSheet {
  static Future<T?> choose<T extends Object>(
    BuildContext context, {
    required String title,
    required Map<T, String> choices,
    required T selected,
  }) => show<T>(
    context,
    title: title,
    child: Builder(
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in choices.entries)
            AppSheetOption(
              label: option.value,
              selected: option.key == selected,
              onTap: () => Navigator.pop(sheetContext, option.key),
            ),
        ],
      ),
    ),
  );

  static Future<T?> show<T>(
    BuildContext context, {
    String? title,
    String? description,
    Widget? titleTrailing,
    required Widget child,
    bool scrollable = true,
    double? heightFactor,
    bool dark = false,
    bool isDismissible = true,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(20, 0, 20, 8),
  }) {
    final colors = dark ? AppColors.dark : context.appColors;
    final reduced =
        AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);
    final fg = colors.text;
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      isDismissible: isDismissible,
      enableDrag: isDismissible,
      constraints: const BoxConstraints(maxWidth: 640),
      sheetAnimationStyle: reduced
          ? AnimationStyle.noAnimation
          : AnimationStyle(
              duration: AppAnimations.page,
              reverseDuration: AppAnimations.pageReverse,
            ),
      backgroundColor: Colors.transparent,
      barrierColor: colors.scrim,
      useSafeArea: true,
      builder: (ctx) {
        final bottom = MediaQuery.paddingOf(ctx).bottom;
        final keyboard = MediaQuery.viewInsetsOf(ctx).bottom;
        final inset = padding.add(
          EdgeInsets.only(bottom: bottom + AppSpacing.sm),
        );
        final header = <Widget>[
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.title,
                          ),
                        ),
                        if (description != null && keyboard == 0) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(description, style: colors.typography.bodySub),
                        ],
                      ],
                    ),
                  ),
                  if (titleTrailing != null) titleTrailing,
                ],
              ),
            )
          else
            const SizedBox(height: AppSpacing.md),
        ];
        final content = Padding(padding: inset, child: child);
        final body = scrollable
            ? SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...header, content],
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...header,
                  Flexible(child: content),
                ],
              );
        final sheetContent = AnimatedPadding(
          duration: reduced ? Duration.zero : AppAnimations.fast,
          curve: AppAnimations.curve,
          padding: EdgeInsets.only(bottom: keyboard),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * (heightFactor ?? 0.88),
            ),
            child: Material(
              color: colors.sheet,
              elevation: 4,
              surfaceTintColor: Colors.transparent,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.sheet),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isDismissible)
                    SizedBox(
                      height: AppSpacing.xxxl,
                      child: Center(
                        child: Container(
                          width: 36,
                          height: AppSpacing.xs,
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: .32),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  Flexible(child: body),
                ],
              ),
            ),
          ),
        );
        return dark
            ? Theme(
                data: Theme.of(ctx).copyWith(extensions: [colors]),
                child: sheetContent,
              )
            : sheetContent;
      },
    );
  }
}

class AppSheetOption extends StatelessWidget {
  final String label;
  final String? description;
  final bool selected;
  final VoidCallback onTap;
  final Object? icon;
  final Widget? trailing;

  const AppSheetOption({
    super.key,
    required this.label,
    this.description,
    required this.selected,
    required this.onTap,
    this.icon,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(AppRadius.md);
    return Semantics(
      button: true,
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Material(
          color: selected ? colors.selected : colors.layer,
          shape: RoundedRectangleBorder(borderRadius: radius),
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.touchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  if (icon != null) ...[
                    AppIcon(
                      icon!,
                      size: AppIconSize.md,
                      color: selected ? colors.accent : colors.textSub,
                    ),
                    const SizedBox(width: AppSpacing.md),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: selected
                              ? colors.typography.bodyStrong
                              : colors.typography.body,
                        ),
                        if (description != null && description!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Text(
                              description!,
                              style: colors.typography.bodySub,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  trailing ??
                      AppIcon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        size: AppIconSize.md,
                        color: selected ? colors.accent : colors.textSub,
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
