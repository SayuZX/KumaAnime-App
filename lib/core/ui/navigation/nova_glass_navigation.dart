import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/surfaces/nova_glass.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

class NovaGlassNavItem {
  const NovaGlassNavItem({
    required this.icon,
    required this.label,
    this.compactLabel,
    this.selectedIcon,
    this.badge = 0,
  });

  final Object icon;
  final Object? selectedIcon;
  final String label;
  final String? compactLabel;
  final int badge;
}

class NovaGlassNavigationBar extends StatelessWidget {
  const NovaGlassNavigationBar({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
    this.height = defaultHeight,
  });

  static const double defaultHeight = AppSpacing.navBarHeight;
  final List<NovaGlassNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;
  final double height;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.navBottomGap,
      ),
      child: Center(
        heightFactor: 1,
        child: SizedBox(
          width: (items.length * 68.0 + AppSpacing.sm).clamp(168.0, 380.0),
          height: height,
          child: _Dock(items: items, index: index, onSelect: onSelect),
        ),
      ),
    ),
  );
}

class NovaGlassRail extends StatelessWidget {
  const NovaGlassRail({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
    this.width = defaultWidth,
  });

  static const double defaultWidth = AppSpacing.navRailWidth;
  final List<NovaGlassNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;
  final double width;

  @override
  Widget build(BuildContext context) => SafeArea(
    left: Directionality.of(context) == TextDirection.ltr,
    right: Directionality.of(context) == TextDirection.rtl,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 0, 8),
      child: Center(
        widthFactor: 1,
        child: SizedBox(
          width: width,
          height: (items.length * 52.0 + 8).clamp(150.0, 336.0),
          child: _Dock(
            items: items,
            index: index,
            onSelect: onSelect,
            vertical: true,
          ),
        ),
      ),
    ),
  );
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.items,
    required this.index,
    required this.onSelect,
    this.vertical = false,
  });

  final List<NovaGlassNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final colors = context.appColors;
    final motion = !AppAnimations.disabled(context);
    final selected = index.clamp(0, items.length - 1);
    final position = items.length == 1
        ? 0.0
        : 2 * selected / (items.length - 1) - 1;
    final radius = BorderRadius.circular(AppRadius.pill);
    return NovaGlassSurface(
      borderRadius: radius,
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labels =
              !vertical &&
              constraints.maxWidth / items.length >= 56 &&
              MediaQuery.textScalerOf(context).scale(11) <= 13;
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedAlign(
                duration: motion ? AppAnimations.normal : Duration.zero,
                curve: AppAnimations.enter,
                alignment: AlignmentDirectional(
                  vertical ? 0 : position,
                  vertical ? position : 0,
                ),
                child: FractionallySizedBox(
                  widthFactor: vertical ? 1 : 1 / items.length,
                  heightFactor: vertical ? 1 / items.length : 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.selected,
                      borderRadius: radius,
                      border: MediaQuery.highContrastOf(context)
                          ? Border.all(color: colors.accent)
                          : null,
                    ),
                  ),
                ),
              ),
              Flex(
                direction: vertical ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, item) in items.indexed)
                    Expanded(
                      child: _NavCell(
                        item: item,
                        active: i == selected,
                        showLabel: labels,
                        onTap: () {
                          if (i == selected) return;
                          if (motion &&
                              currentUserSettings?.hapticFeedback != false) {
                            HapticFeedback.selectionClick();
                          }
                          onSelect(i);
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _NavCell extends StatelessWidget {
  const _NavCell({
    required this.item,
    required this.active,
    required this.showLabel,
    required this.onTap,
  });

  final NovaGlassNavItem item;
  final bool active;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final tint = active ? colors.accent : colors.textSub;
    return Semantics(
      selected: active,
      button: true,
      label: item.badge > 0 ? '${item.label}, ${item.badge}' : item.label,
      child: Tooltip(
        excludeFromSemantics: true,
        message: item.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: ExcludeSemantics(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: item.badge > 0,
                    backgroundColor: colors.accent,
                    textColor: colors.onAccent,
                    label: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.25,
                      child: Text(item.badge > 99 ? '99+' : '${item.badge}'),
                    ),
                    child: AppIcon(
                      active ? (item.selectedIcon ?? item.icon) : item.icon,
                      active: active,
                      size: AppIconSize.nav,
                      color: tint,
                    ),
                  ),
                  if (showLabel)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
                      child: Text(
                        item.compactLabel ?? item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.caption.copyWith(
                          color: tint,
                          height: 1.1,
                          fontSize: 11,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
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
