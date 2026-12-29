import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/floatyBar/controller.dart';

class FluentNavItem {
  final Object icon;
  final Object activeIcon;
  final String label;

  const FluentNavItem({
    required this.icon,
    Object? activeIcon,
    required this.label,
  }) : activeIcon = activeIcon ?? icon;
}

class FluentSideNav extends StatefulWidget {
  const FluentSideNav({
    super.key,
    required this.items,
    required this.controller,
    this.expandedWidth = 200,
    this.collapsedWidth = 64,
    this.expandBreakpoint = 900,
  });
  final List<FluentNavItem> items;
  final FloatyBottomBarController controller;
  final double expandedWidth, collapsedWidth, expandBreakpoint;

  @override
  State<FluentSideNav> createState() => _FluentSideNavState();
}

class _FluentSideNavState extends State<FluentSideNav> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final screen = MediaQuery.sizeOf(context).width;
    final expanded =
        screen >= widget.expandBreakpoint || (_hovered && screen >= 720);
    final width = expanded ? widget.expandedWidth : widget.collapsedWidth;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: AppAnimations.disabled(context)
            ? Duration.zero
            : AppAnimations.normal,
        curve: AppAnimations.curve,
        width: width,
        decoration: BoxDecoration(
          color: palette.background,
          border: Border(right: BorderSide(color: palette.stroke)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final labels = constraints.maxWidth >= widget.expandedWidth - 2;
            return ValueListenableBuilder<int>(
              valueListenable: widget.controller.currentIndexNotifier,
              builder: (_, current, __) {
                Widget destination(int i) {
                  final item = widget.items[i];
                  final active = current == i;
                  final color = active ? palette.accent : palette.textSub;
                  return Semantics(
                    selected: active,
                    button: true,
                    label: item.label,
                    child: Tooltip(
                      message: labels ? '' : item.label,
                      excludeFromSemantics: true,
                      child: Material(
                        color: active ? palette.accentSoft : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: InkWell(
                          onTap: () => widget.controller.currentIndex = i,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          child: ExcludeSemantics(
                            child: SizedBox(
                              height: 48,
                              child: Row(
                                mainAxisAlignment: labels
                                    ? MainAxisAlignment.start
                                    : MainAxisAlignment.center,
                                children: [
                                  if (labels) const SizedBox(width: 16),
                                  AppIcon(
                                    active ? item.activeIcon : item.icon,
                                    active: active,
                                    size: AppIconSize.nav,
                                    color: color,
                                  ),
                                  if (labels) ...[
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        style: palette.typography.bodyStrong
                                            .copyWith(color: color),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      if (constraints.maxHeight > 200)
                        SizedBox(
                          height: 64,
                          child: Row(
                            mainAxisAlignment: labels
                                ? MainAxisAlignment.start
                                : MainAxisAlignment.center,
                            children: [
                              const NovaMark(size: 34),
                              if (labels) const SizedBox(width: AppSpacing.md),
                              if (labels)
                                Expanded(
                                  child: Text(
                                    appName,
                                    style: palette.typography.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: ListView.separated(
                          itemCount: widget.items.length - 1,
                          itemBuilder: (_, index) => destination(index),
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 4),
                        ),
                      ),
                      Divider(color: palette.stroke),
                      destination(widget.items.length - 1),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
