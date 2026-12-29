import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// Keep actions on the same baseline as Chats. On narrow split panes with
/// large text, give the title its own line instead of clipping the controls.
class InboxHeader extends StatelessWidget {
  const InboxHeader({
    super.key,
    this.back,
    required this.title,
    required this.actions,
    this.identity,
    this.archived = false,
  });
  final VoidCallback? back;
  final String title;
  final List<Widget> actions;
  final Widget? identity;
  final bool archived;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scale = MediaQuery.textScalerOf(context);
    final text =
        identity ??
        Semantics(
          header: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: colors.typography.display.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: archived ? 24 : 28,
            ),
          ),
        );
    final leading = back == null
        ? null
        : AppIconButton(
            icon: Directionality.of(context) == TextDirection.rtl
                ? NovaIcons.chevronRight
                : NovaIcons.chevronLeft,
            tooltip: archived
                ? MaterialLocalizations.of(context).backButtonTooltip
                : AppLocalizations.of(context).settingsBackToApp,
            onPressed: back,
          );
    return LayoutBuilder(
      builder: (_, bounds) {
        final available =
            bounds.maxWidth -
            AppSpacing.touchTarget *
                (actions.length + (leading == null ? 0 : 1)) -
            AppSpacing.xxxl;
        final wrap =
            actions.isNotEmpty &&
            available <
                (identity == null
                    ? scale.scale(28) * 3
                    : 44 + scale.scale(14) * 3);
        return Padding(
          padding: const EdgeInsetsDirectional.only(
            top: AppSpacing.xs,
            end: AppSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (leading != null) leading,
                  if (!wrap) ...[
                    if (leading == null) const SizedBox(width: AppSpacing.lg),
                    Expanded(child: text),
                  ] else
                    const Spacer(),
                  if (bounds.maxWidth <
                      AppSpacing.touchTarget *
                              (actions.length + (leading == null ? 0 : 1)) +
                          AppSpacing.xs)
                    Flexible(
                      flex: 8,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: actions,
                        ),
                      ),
                    )
                  else
                    ...actions,
                ],
              ),
              if (wrap)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpacing.lg,
                  ),
                  child: text,
                ),
            ],
          ),
        );
      },
    );
  }
}

class InboxComposeButton extends StatelessWidget {
  const InboxComposeButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return IconButton(
      tooltip: AppLocalizations.of(context).ncNewChat,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(30),
        maximumSize: const Size.square(30),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: EdgeInsets.zero,
        backgroundColor: colors.accent,
        foregroundColor: colors.onAccent,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ),
      icon: NovaIcon(
        NovaIcons.add,
        size: AppIconSize.md,
        color: colors.onAccent,
      ),
    );
  }
}

class InboxSelectionHeader extends StatelessWidget {
  const InboxSelectionHeader({
    super.key,
    required this.count,
    required this.muted,
    required this.onExit,
    required this.onArchive,
    this.archived = false,
    this.onRead,
    required this.onMute,
    required this.onDelete,
  });
  final int count;
  final bool muted;
  final VoidCallback onExit;
  final VoidCallback onArchive;
  final bool archived;
  final VoidCallback? onRead;
  final VoidCallback onMute;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Row(
      children: [
        AppIconButton(
          icon: NovaIcons.close,
          tooltip: loc.ncCancel,
          onPressed: onExit,
        ),
        Expanded(
          child: Text(
            loc.ncSelected(count),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.appColors.typography.subtitle,
          ),
        ),
        Flexible(
          flex: 2,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onRead != null)
                  AppIconButton(
                    icon: AppIcons.tick02,
                    tooltip: loc.ncMarkRead,
                    onPressed: onRead,
                  ),
                AppIconButton(
                  icon: AppIcons.archive,
                  tooltip: archived ? loc.ncUnarchive : loc.ncArchive,
                  onPressed: onArchive,
                ),
                AppIconButton(
                  icon: muted
                      ? AppIcons.notification03
                      : AppIcons.notificationOff01,
                  tooltip: muted ? loc.ncUnmute : loc.ncMute,
                  onPressed: onMute,
                ),
                AppIconButton(
                  icon: AppIcons.delete02,
                  tooltip: loc.ncDelete,
                  color: context.appColors.danger,
                  onPressed: onDelete,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
