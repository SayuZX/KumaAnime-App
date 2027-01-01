import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/services/artwork_palette_service.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';

/// The backdrop is painted independently from the cover and player controls.
class MeshAmbientBackground extends StatelessWidget {
  const MeshAmbientBackground({
    super.key,
    required this.style,
    required this.artUrl,
    this.fallback,
    this.animate = true,
    this.playing = false,
    this.blur = 20,
  });

  final MusicBackgroundStyle style;
  final String artUrl;
  final MusicArtworkPalette? fallback;
  final bool animate;
  final bool playing;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    if (colors.isAmoled || style == MusicBackgroundStyle.amoled) {
      return const ColoredBox(color: Colors.black);
    }
    if ((artUrl.isEmpty && fallback == null) ||
        MediaQuery.highContrastOf(context)) {
      return ColoredBox(color: colors.background);
    }
    final motion = animate && !AppAnimations.disabled(context);
    return RepaintBoundary(
      child: _ArtworkWash(
        url: artUrl,
        builder: (extracted) {
          final palette = extracted ?? fallback;
          final dark = colors.isDark;
          final background = colors.background;
          final duration = motion
              ? const Duration(milliseconds: 1200)
              : Duration.zero;
          Color tone(Color color, double amount) {
            final hsl = HSLColor.fromColor(color);
            final ink = hsl
                .withSaturation((hsl.saturation * 1.35).clamp(0.0, .86))
                .withLightness(dark ? .36 : .68)
                .toColor();
            return Color.lerp(background, ink, dark ? amount : amount * .75)!;
          }

          final first = palette == null
              ? background
              : tone(palette.primary, .82);
          final second = palette == null
              ? background
              : tone(palette.secondary, .64);
          final foot = palette == null
              ? background
              : tone(palette.primary, dark ? .45 : .18);
          final mesh = style != MusicBackgroundStyle.gradient;
          final image = style == MusicBackgroundStyle.blur && artUrl.isNotEmpty
              ? ArtworkPaletteService.coverProvider(artUrl)
              : null;
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedContainer(
                duration: duration,
                curve: AppAnimations.curve,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [first, second, foot],
                    stops: const [0, .46, 1],
                  ),
                ),
              ),
              if (image != null)
                ClipRect(
                  child: Opacity(
                    opacity: dark ? .44 : .23,
                    child: ImageFiltered(
                      enabled: blur > 0,
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: blur,
                        sigmaY: blur,
                        tileMode: ui.TileMode.clamp,
                      ),
                      child: AnimatedSwitcher(
                        duration: duration,
                        child: Image(
                          key: ValueKey(artUrl),
                          image: ResizeImage(image, width: 128),
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              if (mesh && palette != null)
                _AmbientLights(
                  moving: motion && playing && AppAnimations.intensity > .25,
                  first: first,
                  second: second,
                  duration: duration,
                  spread: .88,
                ),
              if (image != null)
                AnimatedContainer(
                  duration: duration,
                  curve: AppAnimations.curve,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        background.withValues(alpha: .10),
                        foot.withValues(alpha: .82),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ArtworkWash extends StatefulWidget {
  const _ArtworkWash({required this.url, required this.builder});
  final String url;
  final Widget Function(MusicArtworkPalette?) builder;

  @override
  State<_ArtworkWash> createState() => _ArtworkWashState();
}

class _ArtworkWashState extends State<_ArtworkWash> {
  Future<MusicArtworkPalette?>? _load() => widget.url.isEmpty
      ? null
      : ArtworkPaletteService.instance.extract(widget.url);
  late Future<MusicArtworkPalette?>? _palette = _load();

  @override
  void didUpdateWidget(_ArtworkWash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url) {
      // FutureBuilder keeps the last palette while the next cover loads.
      _palette = _load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<MusicArtworkPalette?>(
    future: _palette,
    builder: (context, snapshot) =>
        widget.builder(_palette == null ? null : snapshot.data),
  );
}

class _AmbientLights extends StatefulWidget {
  const _AmbientLights({
    required this.moving,
    required this.first,
    required this.second,
    required this.duration,
    required this.spread,
  });
  final bool moving;
  final Color first;
  final Color second;
  final Duration duration;
  final double spread;

  @override
  State<_AmbientLights> createState() => _AmbientLightsState();
}

class _AmbientLightsState extends State<_AmbientLights>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  );

  @override
  void initState() {
    super.initState();
    if (widget.moving) _clock.repeat();
  }

  @override
  void didUpdateWidget(_AmbientLights oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.moving == oldWidget.moving) return;
    if (widget.moving) {
      _clock.repeat();
    } else {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.appColors.isDark;
    Widget glow(Color color, double phase, double x, double y) {
      final tint = Color.lerp(color, dark ? Colors.white : Colors.black, .22)!;
      return TweenAnimationBuilder<Color?>(
        duration: widget.duration,
        curve: AppAnimations.curve,
        tween: ColorTween(end: tint.withValues(alpha: dark ? .36 : .18)),
        builder: (context, value, _) => CustomPaint(
          painter: _GlowPainter(_clock, value!, widget.spread, phase, x, y),
        ),
      );
    }

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          glow(widget.second, 0, .27, .24),
          glow(widget.first, math.pi * .75, .66, .54),
        ],
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.clock, this.color, this.spread, this.phase, this.x, this.y)
    : colors = [color, color.withValues(alpha: 0)],
      super(repaint: clock);

  final Animation<double> clock;
  final Color color;
  final double spread;
  final double phase;
  final double x;
  final double y;
  final List<Color> colors;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final angle = clock.value * 2 * math.pi + phase;
    final center = Offset(
      size.width * (x + .23 * math.sin(angle)),
      size.height * (y + .13 * math.cos(angle * 2)),
    );
    _paint.shader = ui.Gradient.radial(
      center,
      size.shortestSide * spread,
      colors,
    );
    canvas.drawRect(Offset.zero & size, _paint);
  }

  @override
  bool shouldRepaint(_GlowPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.spread != spread ||
      oldDelegate.phase != phase ||
      oldDelegate.x != x ||
      oldDelegate.y != y;
}

class PlaylistCollageCover extends StatelessWidget {
  const PlaylistCollageCover({
    super.key,
    required this.name,
    required this.tracks,
    required this.size,
    this.radius = AppRadius.md,
  });

  final String name;
  final List<MusicTrack> tracks;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final arts = <String, MusicTrack>{};
    for (final track in tracks) {
      if (track.art.isNotEmpty) {
        arts[track.art] = track;
      } else if (track.isNative) {
        arts[track.id] = track;
      }
      if (arts.length == 4) break;
    }
    final grid = arts.length == 4;
    final side = grid ? size / 2 : size;
    final colors = context.appColors;
    return Semantics(
      image: true,
      label: name,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox.square(
          dimension: size,
          child: arts.isEmpty
              ? ColoredBox(
                  color: colors.tint(colors.iris),
                  child: Center(
                    child: NovaIcon(
                      NovaIcons.queue,
                      color: colors.iris,
                      size: (size * .42).clamp(16.0, 36.0),
                    ),
                  ),
                )
              : Wrap(
                  children: [
                    for (final track in arts.values.take(grid ? 4 : 1))
                      TrackCover(track, size: side, radius: 0),
                  ],
                ),
        ),
      ),
    );
  }
}
