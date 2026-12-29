import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/buttons/app_icon_button.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

class FluentAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;
  final Widget? leading;
  final Color? backgroundColor;

  const FluentAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.showBack = true,
    this.onBack,
    this.leading,
    this.backgroundColor,
  });

  @override
  // Scaffold uses this as an upper bound. A single-line toolbar stays 56 dp;
  // long localized titles can reflow rather than losing the page identity.
  Size get preferredSize => const Size.fromHeight(144);

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    final row = SafeArea(
      bottom: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            const SizedBox(width: AppSpacing.sm),
            if (leading != null)
              leading!
            else if (showBack)
              _BackButton(onBack: onBack)
            else
              const SizedBox(width: AppSpacing.sm),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Semantics(
                header: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      flex: 2,
                      child: Tooltip(
                        message: title,
                        excludeFromSemantics: true,
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              hasSubtitle ||
                                  MediaQuery.textScalerOf(context).scale(16) >
                                      20
                              ? palette.typography.subtitle
                              : palette.typography.title,
                        ),
                      ),
                    ),
                    if (hasSubtitle)
                      Flexible(
                        child: Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: palette.typography.caption,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ...actions,
            const SizedBox(width: AppSpacing.sm),
          ],
        ),
      ),
    );
    return Material(color: backgroundColor ?? palette.background, child: row);
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: onBack ?? () => Navigator.of(context).maybePop(),
      icon: Directionality.of(context) == TextDirection.rtl
          ? AppIcons.arrowRight01
          : AppIcons.arrowLeft01,
    );
  }
}

class FluentLargeTitleBar extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final bool showBack;
  final Widget? bottom;
  final double bottomHeight;

  const FluentLargeTitleBar({
    super.key,
    required this.title,
    this.actions = const [],
    this.showBack = false,
    this.bottom,
    this.bottomHeight = 0,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final hasControls = showBack || actions.isNotEmpty;
    final reduce =
        AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final titleSpace = MediaQuery.textScalerOf(context).scale(26);
    final titleThreshold = hasControls ? titleSpace * 1.2 + 4 : 8.0;
    return SliverAppBar(
      pinned: true,
      expandedHeight: (hasControls ? 68 : 40) + titleSpace * 1.2 + bottomHeight,
      backgroundColor: palette.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      centerTitle: false,
      leading: showBack ? const _BackButton() : null,
      titleSpacing: showBack ? AppSpacing.xs : gutter,
      title: Builder(
        builder: (context) {
          final bar = context
              .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
          final extent = bar.currentExtent - bar.minExtent;
          final opacity = reduce
              ? (extent <= titleThreshold ? 1.0 : 0.0)
              : ((titleThreshold - extent) / 8).clamp(0.0, 1.0);
          return Opacity(
            opacity: opacity,
            alwaysIncludeSemantics: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: palette.typography.subtitle,
            ),
          );
        },
      ),
      actions: [
        ...actions,
        const SizedBox(width: AppSpacing.sm),
      ],
      bottom: bottom == null
          ? null
          : PreferredSize(
              preferredSize: Size.fromHeight(bottomHeight),
              child: SizedBox(height: bottomHeight, child: bottom),
            ),
      flexibleSpace: Builder(
        builder: (context) {
          final bar = context
              .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>()!;
          final extent = bar.currentExtent - bar.minExtent;
          final opacity = reduce
              ? (extent <= titleThreshold ? 0.0 : 1.0)
              : ((extent - titleThreshold + 4) / 16).clamp(0.0, 1.0);
          return IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                opacity: opacity,
                child: Container(
                  alignment: AlignmentDirectional.bottomStart,
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    0,
                    gutter,
                    bottomHeight + 8,
                  ),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: palette.typography.display.copyWith(fontSize: 26),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
