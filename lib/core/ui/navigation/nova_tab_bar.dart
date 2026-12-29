import 'dart:math' as math;

import 'package:kumaanime/core/animations/nova_motion.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A controlled strip: the page owns selection and scroll state of its content.
/// Only the horizontal strip follows a changed selection, never the outer page.
class NovaTabBar<T> extends StatefulWidget {
  const NovaTabBar({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
    this.margin = EdgeInsets.zero,
  }) : _segmented = false,
       pill = false;

  const NovaTabBar._segments({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    required this.margin,
    required this.iconOf,
    required this.pill,
  }) : _segmented = true;

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final Object? Function(T)? iconOf;
  final EdgeInsetsGeometry margin;
  final bool _segmented, pill;

  @override
  State<NovaTabBar<T>> createState() => _NovaTabBarState<T>();
}

class FluentSegmented<T> extends NovaTabBar<T> {
  const FluentSegmented({
    super.key,
    required super.values,
    required super.selected,
    required super.labelOf,
    required super.onChanged,
    super.iconOf,
    super.margin = const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    super.pill = false,
  }) : super._segments();
}

class _NovaTabBarState<T> extends State<NovaTabBar<T>> {
  final _scroll = ScrollController(keepScrollOffset: false);
  (int, double, double, double, double)? _layout;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reveal(
    int index,
    double start,
    double end,
    double viewport,
    double pageStart,
  ) {
    final next = (index, start, end, viewport, pageStart);
    if (_layout == next) return;
    final animate = _layout != null;
    _layout = next;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _layout != next) return;
      final position = _scroll.position;
      if (position.pixels <= start && position.pixels + viewport >= end - .01)
        return;
      final target = pageStart.clamp(0.0, position.maxScrollExtent);
      final duration = NovaMotion.duration(context, NovaMotion.content);
      if (!animate || duration == Duration.zero) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: duration,
          curve: NovaMotion.standard,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.values.isEmpty) return const SizedBox.shrink();
    final colors = context.appColors;
    final segmented = widget._segmented;
    final radius = BorderRadius.circular(
      widget.pill ? AppRadius.pill : AppRadius.md,
    );
    final style = DefaultTextStyle.of(context).style
        .merge(colors.typography.bodySub.copyWith(fontWeight: FontWeight.w600));
    final labels = widget.values.map(widget.labelOf).toList(growable: false);
    final index = math.max(0, widget.values.indexOf(widget.selected));
    final icons = widget.iconOf == null
        ? null
        : widget.values.map(widget.iconOf!).toList(growable: false);
    final duration = NovaMotion.duration(context, NovaMotion.content);
    final padding = segmented ? AppSpacing.sm : AppSpacing.md;
    return Padding(
      padding: widget.margin,
      child: Material(
        color: segmented ? colors.layer : Colors.transparent,
        borderRadius: radius,
        child: LayoutBuilder(
          builder: (context, box) {
            final painter = TextPainter(
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            );
            var total = 0.0;
            final widths = List<double>.generate(labels.length, (i) {
              painter.text = TextSpan(text: labels[i], style: style);
              painter.layout();
              final icon = icons?[i] == null
                  ? 0.0
                  : AppIconSize.sm + AppSpacing.xs;
              final width = math.max(
                AppSpacing.touchTarget,
                painter.width.ceilToDouble() + 2 * padding + icon,
              );
              total += width;
              return width;
            }, growable: false);
            painter.dispose();
            final available = box.hasBoundedWidth ? box.maxWidth : total;
            final overflow =
                total > available &&
                labels.length > 2 &&
                available >= 2 * AppSpacing.touchTarget;
            final viewport =
                available - (overflow ? AppSpacing.touchTarget : 0);
            var pageStart = 0.0;
            if (!overflow) {
              final cell = viewport / labels.length;
              if (total > viewport || widths.every((w) => w <= cell)) {
                widths.fillRange(0, labels.length, cell);
              } else {
                final extra = (viewport - total) / labels.length;
                for (var i = 0; i < widths.length; i++) {
                  widths[i] += extra;
                }
              }
            } else {
              // Menu jumps land on whole labels, including the final group.
              // The strip still accepts a free horizontal drag between groups.
              var first = 0;
              while (first < widths.length) {
                var end = first;
                var used = 0.0;
                while (end < widths.length) {
                  final width = math.min(widths[end], viewport);
                  if (used + width > viewport) break;
                  widths[end++] = width;
                  used += width;
                }
                if (end == widths.length - 1 &&
                    end - first > 2 &&
                    widths[end - 1] + widths[end] <= viewport) {
                  used -= widths[--end];
                }
                final extra = (viewport - used) / (end - first);
                for (var i = first; i < end; i++) {
                  widths[i] += extra;
                }
                if (index >= end) pageStart += viewport;
                first = end;
              }
            }
            var start = 0.0;
            for (var i = 0; i < index; i++) {
              start += widths[i];
            }
            _reveal(index, start, start + widths[index], viewport, pageStart);
            final strip = Stack(
              children: [
                AnimatedPositionedDirectional(
                  duration: duration,
                  curve: NovaMotion.standard,
                  start: start,
                  width: widths[index],
                  top: segmented ? AppSpacing.xs : null,
                  bottom: segmented ? AppSpacing.xs : 0,
                  height: segmented ? null : 3,
                  child: Container(
                    margin: EdgeInsets.symmetric(
                      horizontal: segmented ? AppSpacing.xs : padding,
                    ),
                    decoration: BoxDecoration(
                      color: segmented ? colors.selected : colors.accent,
                      borderRadius: BorderRadius.circular(
                        segmented && !widget.pill
                            ? AppRadius.sm
                            : AppRadius.pill,
                      ),
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        SizedBox(
                          width: widths[i],
                          child: Semantics(
                            button: true,
                            selected: i == index,
                            child: InkWell(
                              borderRadius: radius,
                              onTap: () => widget.onChanged(widget.values[i]),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: AppSpacing.touchTarget,
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: padding,
                                  vertical: AppSpacing.sm,
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (icons?[i] case final icon?
                                        when widths[i] >= 80 &&
                                            (overflow ||
                                                total <= viewport)) ...[
                                      AppIcon(
                                        icon,
                                        size: AppIconSize.sm,
                                        color: i == index
                                            ? colors.accent
                                            : colors.muted,
                                      ),
                                      const SizedBox(width: AppSpacing.xs),
                                    ],
                                    Flexible(
                                      child: Text(
                                        labels[i],
                                        textAlign: TextAlign.center,
                                        maxLines:
                                            box.hasBoundedHeight &&
                                                box.maxHeight < 64
                                            ? 1
                                            : null,
                                        overflow: box.hasBoundedHeight
                                            ? TextOverflow.ellipsis
                                            : TextOverflow.visible,
                                        style: style.copyWith(
                                          color: i == index
                                              ? colors.accent
                                              : colors.textSub,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
            if (!overflow) return strip;
            return Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    child: strip,
                  ),
                ),
                PopupMenuButton<int>(
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  icon: AppIcon(
                    Icons.expand_more_rounded,
                    color: colors.textSub,
                  ),
                  initialValue: index,
                  onSelected: (i) => widget.onChanged(widget.values[i]),
                  itemBuilder: (_) => [
                    for (var i = 0; i < labels.length; i++)
                      CheckedPopupMenuItem(
                        value: i,
                        checked: i == index,
                        child: Text(labels[i]),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
