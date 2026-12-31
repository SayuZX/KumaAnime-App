import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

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
  const NovaCardStyle({this.radius = AppRadius.lg});
  final double radius;
  @override
  NovaCardStyle copyWith({double? radius}) =>
      NovaCardStyle(radius: radius ?? this.radius);
  @override
  NovaCardStyle lerp(NovaCardStyle? other, double t) {
    if (other == null) return this;
    return NovaCardStyle(radius: radius + (other.radius - radius) * t);
  }
}

class NovaCard extends StatelessWidget {
  const NovaCard({
    super.key,
    required this.child,
    this.variant = NovaCardVariant.standard,
    this.onTap,
    this.onLongPress,
    this.padding,
    this.margin,
    this.radius,
    this.color,
    this.border = false,
    this.shadowLevel = 0,
  });
  final Widget child;
  final NovaCardVariant variant;
  final VoidCallback? onTap, onLongPress;
  final EdgeInsetsGeometry? padding, margin;
  final double? radius;
  final Color? color;
  final bool border;
  final int shadowLevel;

  @override
  Widget build(BuildContext context) {
    final style =
        Theme.of(context).extension<NovaCardStyle>() ?? const NovaCardStyle();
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
    return AppAnimatedCard(
      color: color,
      padding: inset,
      margin: margin,
      border: border || MediaQuery.highContrastOf(context),
      radius: radius ?? (compact ? AppRadius.md : style.radius),
      shadowLevel: shadowLevel,
      onTap: onTap,
      onLongPress: onLongPress,
      enableScale: !AppAnimations.disabled(context),
      child: child,
    );
  }
}
