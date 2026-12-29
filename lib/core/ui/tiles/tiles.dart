import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/surfaces/app_surface.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';

class FluentSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry padding;

  const FluentSectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 12, 8),
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: palette.typography.subtitle),
            ),
          ),
          if (actionLabel != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.4,
              ),
              child: TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: palette.accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  minimumSize: const Size.square(kMinInteractiveDimension),
                  textStyle: palette.typography.caption.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(actionLabel!, textAlign: TextAlign.end),
              ),
            ),
        ],
      ),
    );
  }
}

class FluentOverline extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;

  const FluentOverline(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(16, 16, 16, 6),
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: palette.typography.bodyStrong.copyWith(color: palette.textSub),
        ),
      ),
    );
  }
}

class FluentTileGroup extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsetsGeometry margin;
  final double dividerIndent;

  const FluentTileGroup({
    super.key,
    required this.children,
    this.dividerIndent = 48,
    this.margin = const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
  });

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) {
        items.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: dividerIndent,
            endIndent: AppSpacing.lg,
            color: context.appColors.stroke,
          ),
        );
      }
    }
    return AppSurface(
      margin: margin,
      border: false,
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }
}

class FluentTile extends StatelessWidget {
  final Object? icon;
  final Widget? leading;
  final String title;
  final Widget Function(Widget title)? titleBuilder;
  final String? description;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool enabled;
  final Color? iconColor;

  const FluentTile({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.titleBuilder,
    this.description,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.enabled = true,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final label = Text(title, style: palette.typography.bodyStrong);
    final lead =
        leading ??
        (icon == null
            ? null
            : AppIcon(icon!, color: iconColor ?? palette.accent));
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                if (lead != null) ...[
                  lead,
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      titleBuilder?.call(label) ?? label,
                      if (description != null && description!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(
                            description!,
                            style: palette.typography.bodySub,
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FluentSwitchTile extends StatelessWidget {
  final Object? icon;
  final String title;
  final String? description;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const FluentSwitchTile({
    super.key,
    this.icon,
    required this.title,
    this.description,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return MergeSemantics(
      child: FluentTile(
        icon: icon,
        title: title,
        description: description,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        trailing: Switch(
          value: value,
          activeThumbColor: palette.onAccent,
          activeTrackColor: palette.accent,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class FluentNavTile extends StatelessWidget {
  final Object icon;
  final String title;
  final String? description;
  final String? value;
  final VoidCallback? onTap;

  const FluentNavTile({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FluentTile(
      icon: icon,
      title: title,
      description: description,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null) ...[
            _TileValue(value!),
            const SizedBox(width: AppSpacing.xs),
          ],
          AppIcon(
            Directionality.of(context) == TextDirection.rtl
                ? AppIcons.arrowLeft01
                : AppIcons.arrowRight01,
            size: 18,
            color: context.appColors.textSub,
          ),
        ],
      ),
    );
  }
}

class _TileValue extends StatelessWidget {
  const _TileValue(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: (MediaQuery.sizeOf(context).width * 0.28).clamp(72.0, 152.0),
      ),
      child: Text(
        value,
        textAlign: TextAlign.end,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: palette.typography.bodySub.copyWith(
          color: palette.accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class FluentValueTile extends StatelessWidget {
  final Object icon;
  final String title;
  final String? description;
  final String value;
  final VoidCallback? onTap;

  const FluentValueTile({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    required this.value,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FluentTile(
      icon: icon,
      title: title,
      description: description,
      onTap: onTap,
      trailing: _TileValue(value),
    );
  }
}

class FluentSliderTile extends StatelessWidget {
  final Object icon;
  final String title;
  final String? description;
  final String? valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  const FluentSliderTile({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    this.enabled = true,
    required this.onChanged,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(icon, size: AppIconSize.md, color: palette.accent),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: Text(title, style: palette.typography.bodyStrong),
                ),
                if (valueLabel != null) _TileValue(valueLabel!),
              ],
            ),
            if (description != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 36,
                  top: AppSpacing.xs,
                ),
                child: Text(description!, style: palette.typography.bodySub),
              ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: palette.accent,
                inactiveTrackColor: palette.textSub.withValues(alpha: 0.22),
                thumbColor: palette.accent,
                overlayColor: palette.accent.withValues(alpha: 0.12),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                onChanged: enabled ? onChanged : null,
                onChangeEnd: enabled ? onChangeEnd : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FluentSegmented<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final Object? Function(T)? iconOf;
  final ValueChanged<T> onChanged;
  final EdgeInsetsGeometry margin;
  final bool pill;

  const FluentSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
    this.iconOf,
    this.margin = const EdgeInsets.symmetric(horizontal: 20),
    this.pill = false,
  });

  static double segmentWidth(
    BuildContext context,
    String label, {
    required bool icon,
  }) {
    final measure = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style
            .merge(context.appColors.typography.bodySub)
            .copyWith(fontWeight: FontWeight.w700),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width =
        measure.width.ceilToDouble() +
        2 * AppSpacing.sm +
        (icon ? AppIconSize.sm + AppSpacing.xs : 0);
    measure.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final index = values.indexOf(selected).clamp(0, values.length - 1);
    final outer = BorderRadius.circular(pill ? 999 : AppRadius.lg);
    final inner = BorderRadius.circular(pill ? 999 : AppRadius.md);
    return Padding(
      padding: margin,
      child: Material(
        color: palette.layer,
        shape: RoundedRectangleBorder(
          borderRadius: outer,
          side: BorderSide(color: palette.stroke),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / values.length;
            final scaler = MediaQuery.textScalerOf(context);
            final compact =
                !constraints.hasBoundedHeight &&
                values.any((value) {
                  final label = labelOf(value);
                  final icon = iconOf != null;
                  final padding =
                      2 * AppSpacing.sm +
                      (icon ? AppIconSize.sm + AppSpacing.xs : 0);
                  if (label.length * scaler.scale(13) + padding < width)
                    return false;
                  return segmentWidth(context, label, icon: icon) > width;
                });
            if (compact) {
              return Column(
                children: [
                  for (final value in values)
                    Material(
                      color: value == selected ? palette.accent : palette.layer,
                      borderRadius: inner,
                      child: _segment(value, inner, palette),
                    ),
                ],
              );
            }
            return Stack(
              children: [
                AnimatedPositionedDirectional(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : AppAnimations.normal,
                  curve: AppAnimations.curve,
                  start: width * index,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: Container(
                    margin: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: inner,
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: Row(
                    children: [
                      for (final value in values)
                        Expanded(
                          child: _segment(value, inner, palette, wrap: false),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _segment(
    T value,
    BorderRadius radius,
    AppColors palette, {
    bool wrap = true,
  }) {
    final active = value == selected;
    final icon = iconOf?.call(value);
    final color = active ? palette.onAccent : palette.textSub;
    final label = labelOf(value);
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        onTap: () => onChanged(value),
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                AppIcon(icon, size: AppIconSize.sm, color: color),
                const SizedBox(width: AppSpacing.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: wrap ? null : 1,
                  overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: palette.typography.bodySub.copyWith(
                    color: color,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FluentProgressBar extends StatelessWidget {
  final double value;
  final double height;
  final Color? color;

  const FluentProgressBar({
    super.key,
    required this.value,
    this.height = 4,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: palette.textSub.withValues(alpha: 0.2),
        valueColor: AlwaysStoppedAnimation(color ?? palette.accent),
      ),
    );
  }
}
