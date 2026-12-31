import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

import '../decorations/event_decoration.dart';
import '../decorations/event_ornament.dart';

enum NovaCardVariant {
  standard,
  media,
  profile,
  chat,
  quest,
  rank,
  event,
  settings,
}

@immutable
class NovaCardStyle extends ThemeExtension<NovaCardStyle> {
  const NovaCardStyle({
    this.radius = AppRadius.lg,
    this.corner = AppSpacing.sm,
    this.tint = .32,
  });
  final double radius, corner, tint;
  @override
  NovaCardStyle copyWith({double? radius, double? corner, double? tint}) =>
      NovaCardStyle(
        radius: radius ?? this.radius,
        corner: corner ?? this.corner,
        tint: tint ?? this.tint,
      );
  @override
  NovaCardStyle lerp(NovaCardStyle? other, double t) {
    if (other == null) return this;
    return NovaCardStyle(
      radius: radius + (other.radius - radius) * t,
      corner: corner + (other.corner - corner) * t,
      tint: tint + (other.tint - tint) * t,
    );
  }
}

class NovaCard extends StatelessWidget {
  const NovaCard({
    super.key,
    required this.child,
    this.variant = NovaCardVariant.standard,
    this.decoration,
    this.onTap,
    this.onLongPress,
    this.padding,
    this.margin,
    this.radius,
    this.color,
    this.border = false,
    this.shadowLevel = 0,
    this.seasonal = true,
  });
  final Widget child;
  final NovaCardVariant variant;
  final NovaEventDecoration? decoration;
  final VoidCallback? onTap, onLongPress;
  final EdgeInsetsGeometry? padding, margin;
  final double? radius;
  final Color? color;
  final bool border, seasonal;
  final int shadowLevel;

  @override
  Widget build(BuildContext context) {
    final style =
        Theme.of(context).extension<NovaCardStyle>() ?? const NovaCardStyle();
    final eligible = switch (variant) {
      NovaCardVariant.media ||
      NovaCardVariant.event ||
      NovaCardVariant.quest ||
      NovaCardVariant.profile ||
      NovaCardVariant.rank => true,
      _ => false,
    };
    final selected = seasonal
        ? (decoration ?? (eligible ? context.eventDecoration : null))
        : null;
    final event = selected?.bannerOnly == true ? null : selected;
    final colors = context.appColors;
    final ink = event?.color ?? colors.accent;
    final compact =
        variant == NovaCardVariant.chat || variant == NovaCardVariant.settings;
    final inset =
        padding ??
        switch (variant) {
          NovaCardVariant.standard ||
          NovaCardVariant.media ||
          NovaCardVariant.settings => EdgeInsets.zero,
          NovaCardVariant.chat => AppSpacing.cardInsetsCompact,
          _ => AppSpacing.cardInsets,
        };
    final decorate =
        eligible &&
        seasonal &&
        inset.resolve(Directionality.of(context)).top >= AppSpacing.md;
    return AppAnimatedCard(
      color: color,
      padding: decorate ? null : inset,
      margin: margin,
      border: border || MediaQuery.highContrastOf(context),
      radius: radius ?? (compact ? AppRadius.md : style.radius),
      shadowLevel: shadowLevel,
      borderColor: event == null
          ? null
          : Color.lerp(colors.stroke, ink, style.tint),
      onTap: onTap,
      onLongPress: onLongPress,
      enableScale: !AppAnimations.disabled(context),
      child: !decorate
          ? child
          : Stack(
              fit: StackFit.passthrough,
              children: [
                Padding(
                  padding: inset.add(
                    const EdgeInsetsDirectional.only(end: AppSpacing.lg),
                  ),
                  child: child,
                ),
                if (event != null)
                  PositionedDirectional(
                    top: AppSpacing.sm,
                    end: style.corner,
                    child: NovaEventOrnament(event: event),
                  ),
              ],
            ),
    );
  }
}
