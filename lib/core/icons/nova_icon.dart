import 'package:flutter_svg/flutter_svg.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:material_ui/material_ui.dart';

enum NovaIconVariant { outlined, filled, active }

/// Optical masters share a 24-unit grid, rounded terminals and a 1.85-unit pen.
enum NovaIcons {
  home,
  updates,
  genres,
  subtitles,
  translate,
  music,
  headphones,
  anime,
  movie,
  library,
  chat,
  history,
  profile,
  settings,
  search,
  play,
  playCircle,
  pause,
  next,
  previous,
  shuffle,
  repeat,
  repeatOne,
  queue,
  volumeHigh,
  volumeLow,
  volumeOff,
  favorite,
  download,
  close,
  chevronDown,
  chevronUp,
  chevronLeft,
  chevronRight,
  add,
  send;

  String asset(NovaIconVariant variant) =>
      'lib/core/ui/icons/svg/${name}_${variant.name}.svg';
}

/// A glyph, not a tap target. Leave [semanticLabel] unset beside visible text.
class NovaIcon extends StatelessWidget {
  const NovaIcon(
    this.icon, {
    super.key,
    this.variant = NovaIconVariant.outlined,
    this.size,
    this.color,
    this.semanticLabel,
  }) : assert(size == null || (size >= 0 && size < double.infinity));

  final NovaIcons icon;
  final NovaIconVariant variant;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final extent = size ?? (theme.size ?? 20).clamp(0.0, 20.0);
    final tint =
        color ??
        (variant == NovaIconVariant.active
            ? context.appColors.accent
            : theme.color ?? context.appColors.text);
    final opacity = theme.opacity ?? 1;
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SvgPicture.asset(
        icon.asset(variant),
        width: extent,
        height: extent,
        colorFilter: ColorFilter.mode(
          opacity == 1 ? tint : tint.withValues(alpha: tint.a * opacity),
          BlendMode.srcIn,
        ),
        excludeFromSemantics: semanticLabel == null,
        semanticsLabel: semanticLabel,
      ),
    );
  }
}
