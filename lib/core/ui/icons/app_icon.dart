import 'package:material_ui/material_ui.dart';
import 'package:hugeicons/hugeicons.dart' show HugeIcon;
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/icons/nova_icon.dart';

abstract final class AppIconSize {
  static const double tiny = 12;
  static const double xs = 14;
  static const double sm = 16;
  static const double inline = 16;
  static const double md = 20;
  static const double nav = 22;
  static const double action = 24;
  static const double lg = 22;
  static const double xl = 28;
  static const double illustration = 36;
}

/// The glyph never expands to fill a larger tap target or input decoration.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
    this.semanticLabel,
    this.active = false,
  }) : assert(icon is HugeIconData || icon is IconData || icon is NovaIcons),
       assert(size == null || (size >= 0 && size < double.infinity));

  final Object icon;
  final double? size;
  final Color? color;
  final double? strokeWidth;
  final String? semanticLabel;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final extent =
        size ??
        (IconTheme.of(context).size ?? AppIconSize.md).clamp(
          0.0,
          AppIconSize.md,
        );
    final custom = switch (icon) {
      NovaIcons data => data,
      HugeIconData data when strokeWidth == null => _vectors[data],
      IconData data => _material[data],
      _ => null,
    };
    if (custom != null) {
      return NovaIcon(
        custom,
        variant: active ? NovaIconVariant.active : NovaIconVariant.outlined,
        size: extent,
        color: color,
        semanticLabel: semanticLabel,
      );
    }
    final glyph = switch (icon) {
      HugeIconData data => HugeIcon(
        icon: data,
        size: extent,
        color: color,
        strokeWidth: strokeWidth,
      ),
      IconData data => Icon(
        data,
        size: extent,
        color: color,
        applyTextScaling: false,
      ),
      _ => throw ArgumentError.value(
        icon,
        'icon',
        'Expected NovaIcons, HugeIconData or IconData',
      ),
    };
    final fitted = Center(
      widthFactor: 1,
      heightFactor: 1,
      child: FittedBox(fit: BoxFit.scaleDown, child: glyph),
    );
    return semanticLabel == null
        ? fitted
        : Semantics(
            label: semanticLabel,
            excludeSemantics: true,
            child: fitted,
          );
  }
}

// HugeIcons exports canonical constant path lists. Only known glyphs opt in;
// vendor icons with an explicit stroke weight keep their original renderer.
const _vectors = <HugeIconData, NovaIcons>{
  AppIcons.home01: NovaIcons.home,
  AppIcons.clock01: NovaIcons.updates,
  AppIcons.clock02: NovaIcons.history,
  AppIcons.grid: NovaIcons.genres,
  AppIcons.subtitle: NovaIcons.subtitles,
  AppIcons.translate: NovaIcons.translate,
  AppIcons.headphones: NovaIcons.headphones,
  AppIcons.bookmark01: NovaIcons.library,
  AppIcons.message01: NovaIcons.chat,
  AppIcons.message02: NovaIcons.chat,
  AppIcons.bubbleChat: NovaIcons.chat,
  AppIcons.userCircle: NovaIcons.profile,
  AppIcons.userCircle02: NovaIcons.profile,
  AppIcons.settings01: NovaIcons.settings,
  AppIcons.settings02: NovaIcons.settings,
  AppIcons.search01: NovaIcons.search,
  AppIcons.tv01: NovaIcons.anime,
  AppIcons.film01: NovaIcons.movie,
  AppIcons.play: NovaIcons.play,
  AppIcons.playCircle: NovaIcons.playCircle,
  AppIcons.playCircle02: NovaIcons.playCircle,
  AppIcons.pause: NovaIcons.pause,
  AppIcons.previous: NovaIcons.previous,
  AppIcons.next: NovaIcons.next,
  AppIcons.repeat: NovaIcons.repeat,
  AppIcons.volumeHigh: NovaIcons.volumeHigh,
  AppIcons.volumeLow: NovaIcons.volumeLow,
  AppIcons.volumeOff: NovaIcons.volumeOff,
  AppIcons.favourite: NovaIcons.favorite,
  AppIcons.download01: NovaIcons.download,
  AppIcons.download04: NovaIcons.download,
  AppIcons.cancel01: NovaIcons.close,
  AppIcons.arrowLeft01: NovaIcons.chevronLeft,
  AppIcons.arrowRight01: NovaIcons.chevronRight,
  AppIcons.arrowUp01: NovaIcons.chevronUp,
  AppIcons.arrowDown01: NovaIcons.chevronDown,
  AppIcons.add01: NovaIcons.add,
  AppIcons.sent: NovaIcons.send,
};

final _material = <IconData, NovaIcons>{
  Icons.home: NovaIcons.home,
  Icons.home_rounded: NovaIcons.home,
  Icons.update_rounded: NovaIcons.updates,
  Icons.graphic_eq_rounded: NovaIcons.music,
  Icons.music_note_rounded: NovaIcons.music,
  Icons.bookmark_rounded: NovaIcons.library,
  Icons.history_rounded: NovaIcons.history,
  Icons.settings_rounded: NovaIcons.settings,
  Icons.search_rounded: NovaIcons.search,
  Icons.movie_rounded: NovaIcons.movie,
  Icons.play_arrow_rounded: NovaIcons.play,
  Icons.play_circle_rounded: NovaIcons.playCircle,
  Icons.pause_rounded: NovaIcons.pause,
  Icons.skip_next_rounded: NovaIcons.next,
  Icons.skip_previous_rounded: NovaIcons.previous,
  Icons.repeat_rounded: NovaIcons.repeat,
  Icons.repeat_one_rounded: NovaIcons.repeatOne,
  Icons.shuffle_rounded: NovaIcons.shuffle,
  Icons.queue_music_rounded: NovaIcons.queue,
  Icons.volume_up_rounded: NovaIcons.volumeHigh,
  Icons.volume_down_rounded: NovaIcons.volumeLow,
  Icons.volume_off_rounded: NovaIcons.volumeOff,
  Icons.download_rounded: NovaIcons.download,
  Icons.close_rounded: NovaIcons.close,
  Icons.add_rounded: NovaIcons.add,
};
