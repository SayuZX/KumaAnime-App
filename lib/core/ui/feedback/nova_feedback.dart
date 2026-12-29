import 'package:kumaanime/core/ui/buttons/app_button.dart';
import 'package:kumaanime/core/ui/buttons/app_icon_button.dart';
import 'package:kumaanime/core/ui/feedback/app_loading.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The page supplies localized copy and recovery. Inline failures must not
/// replace the working sections of a page or steal focus from their controls.
class NovaFeedback extends StatelessWidget {
  const NovaFeedback({
    super.key,
    required this.message,
    this.title,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
    this.busy = false,
    this.error = false,
    this.compact = false,
  }) : assert(onAction == null || actionLabel != null);

  final String message;
  final String? title, actionLabel;
  final Object? icon, actionIcon;
  final VoidCallback? onAction;
  final bool busy, error, compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final symbol = AppIcon(
      icon ?? (error ? AppIcons.alertCircle : AppIcons.search01),
      color: error ? colors.warning : colors.muted,
      size: compact ? AppIconSize.md : AppIconSize.xl,
    );
    final copy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      spacing: AppSpacing.xs,
      children: [
        if (title != null)
          Text(
            title!,
            style: compact
                ? colors.typography.bodyStrong
                : colors.typography.subtitle,
            textAlign: compact ? TextAlign.start : TextAlign.center,
          ),
        if (message.isNotEmpty)
          Text(
            message,
            textAlign: compact ? TextAlign.start : TextAlign.center,
            style: colors.typography.bodySub,
          ),
      ],
    );
    final action = actionLabel == null
        ? null
        : compact && actionIcon != null
        ? busy
              ? const SizedBox.square(
                  dimension: AppSpacing.touchTarget,
                  child: Center(child: AppLoading(size: AppIconSize.md)),
                )
              : AppIconButton(
                  icon: actionIcon!,
                  tooltip: actionLabel!,
                  onPressed: onAction,
                )
        : AppButton.subtle(
            label: actionLabel!,
            onPressed: onAction,
            loading: busy,
            icon: actionIcon,
          );
    return Semantics(
      container: true,
      liveRegion: error,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: compact ? AppSpacing.sm : AppSpacing.xxxl,
        ),
        child: compact
            ? Row(
                children: [
                  symbol,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [copy, if (actionIcon == null) ?action],
                    ),
                  ),
                  if (actionIcon != null) ?action,
                ],
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpacing.sm,
                    children: [symbol, copy, ?action],
                  ),
                ),
              ),
      ),
    );
  }
}
