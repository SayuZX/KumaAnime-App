import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

/// Artwork-only layouts. The official video surface never goes through these.
class MusicArtDesign extends StatefulWidget {
  const MusicArtDesign({
    super.key,
    required this.style,
    required this.playing,
    required this.motion,
    required this.title,
    this.artist = '',
    this.fullBleed = false,
    required this.size,
    required this.position,
    required this.duration,
    required this.child,
  });

  final MusicPlayerStyle style;
  final bool playing;
  final int motion;
  final String title;
  final String artist;
  final bool fullBleed;
  final double size;
  final ValueListenable<int> position;
  final int duration;
  final Widget child;

  @override
  State<MusicArtDesign> createState() => _MusicArtDesignState();
}

class _MusicArtDesignState extends State<MusicArtDesign>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MusicArtDesign oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.motion == 0 ||
        widget.fullBleed ||
        AppAnimations.disabled(context)) {
      _clock.reset();
      return;
    }
    if (!widget.playing ||
        (widget.size <= 72 && widget.style == MusicPlayerStyle.lyricsFirst)) {
      _clock.stop();
      return;
    }
    final vinyl = widget.style == MusicPlayerStyle.vinyl;
    final seconds = widget.motion == 2 ? (vinyl ? 9 : 4) : (vinyl ? 18 : 8);
    final period = Duration(seconds: seconds);
    if (!_clock.isAnimating || _clock.duration != period) {
      _clock.duration = period;
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.size,
    height: widget.style == MusicPlayerStyle.cassette
        ? widget.size / 1.58
        : widget.size,
    child: _design(context),
  );

  Widget _design(BuildContext context) {
    final colors = context.appColors;
    final size = widget.size;
    final art = RepaintBoundary(child: widget.child);
    final expressive = widget.motion == 2;
    if (widget.style == MusicPlayerStyle.vinyl) {
      return RotationTransition(
        turns: _clock,
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: AppTokens.shadow(2),
              gradient: const SweepGradient(
                colors: [
                  Color(0xff101014),
                  Color(0xff48484e),
                  Color(0xff141417),
                  Color(0xff101014),
                  Color(0xff48484e),
                  Color(0xff141417),
                  Color(0xff101014),
                ],
              ),
            ),
            child: CustomPaint(
              painter: const _Grooves(),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  FractionallySizedBox(
                    widthFactor: .62,
                    heightFactor: .62,
                    child: ClipOval(child: FittedBox(child: art)),
                  ),
                  Container(
                    width: size * .073,
                    height: size * .073,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.background,
                      border: Border.all(
                        color: const Color(0xffb6b5b8),
                        width: size * .008,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (widget.style != MusicPlayerStyle.polaroid &&
        widget.style != MusicPlayerStyle.halo &&
        widget.style != MusicPlayerStyle.cassette) {
      final minimal = widget.style == MusicPlayerStyle.minimal;
      final edge = widget.fullBleed;
      final radius = BorderRadius.circular(
        edge ? 0 : math.min(28.0, size * (minimal ? .025 : .09)),
      );
      return AnimatedBuilder(
        animation: _clock,
        builder: (_, child) {
          final pulse = 1 - math.cos(_clock.value * math.pi * 2);
          return Transform.scale(
            scale: 1 - pulse * (expressive ? .024 : .008),
            child: child,
          );
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: edge || minimal ? null : AppTokens.shadow(2),
          ),
          child: ClipRRect(borderRadius: radius, child: art),
        ),
      );
    }
    if (widget.style == MusicPlayerStyle.polaroid) {
      return Center(
        child: AnimatedBuilder(
          animation: _clock,
          builder: (_, child) => Transform.rotate(
            angle:
                -.045 +
                (expressive ? .068 : .028) *
                    math.sin(math.pi * 2 * _clock.value),
            child: child,
          ),
          child: Container(
            width: size * .8,
            height: size * .91,
            padding: EdgeInsets.fromLTRB(size * .04, size * .04, size * .04, 0),
            decoration: BoxDecoration(
              color: const Color(0xfffaf8ef),
              borderRadius: BorderRadius.circular(4),
              boxShadow: const [
                BoxShadow(
                  blurRadius: 16,
                  offset: Offset(0, 8),
                  color: Color(0x38000000),
                ),
              ],
            ),
            child: Column(
              children: [
                AspectRatio(aspectRatio: 1, child: FittedBox(child: art)),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        style: TextStyle(
                          color: const Color(0xff252328),
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          fontSize: size * .055,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final tape = widget.style == MusicPlayerStyle.cassette;
    return Center(
      child: RepaintBoundary(
        child: SizedBox(
          width: size,
          height: tape ? size / 1.58 : size,
          child: CustomPaint(
            foregroundPainter: _MusicArtPainter(
              clock: _clock,
              progress: widget.position,
              duration: widget.duration,
              accent: colors.accent,
              tape: tape,
              playing: widget.playing,
              guide: colors.text.withValues(alpha: .12),
            ),
            child: tape
                ? _CassetteLabel(size, widget.title, widget.artist, art)
                : Padding(
                    padding: EdgeInsets.all(size * .16),
                    child: AnimatedBuilder(
                      animation: _clock,
                      builder: (_, child) => Transform.scale(
                        scale: 1 + .012 * math.sin(6 * math.pi * _clock.value),
                        child: child,
                      ),
                      child: ClipOval(child: FittedBox(child: art)),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _CassetteLabel extends StatelessWidget {
  const _CassetteLabel(this.width, this.title, this.artist, this.art);
  final double width;
  final String title;
  final String artist;
  final Widget art;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xff19171c);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xff242228),
        borderRadius: BorderRadius.circular(width * .04),
        boxShadow: AppTokens.shadow(2),
      ),
      child: Align(
        alignment: const Alignment(0, -.8),
        child: Container(
          width: width * .85,
          height: width * .19,
          padding: EdgeInsets.all(width * .02),
          decoration: BoxDecoration(
            color: const Color(0xfff8f3e8),
            borderRadius: BorderRadius.circular(width * .018),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                AspectRatio(aspectRatio: 1, child: FittedBox(child: art)),
                SizedBox(width: width * .03),
                Expanded(
                  child: FittedBox(
                    alignment: AlignmentDirectional.centerStart,
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: width * .53,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: width * .052,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xff544e50),
                              fontSize: width * .04,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox.square(
                  dimension: width * .08,
                  child: const FittedBox(
                    child: Text(
                      'A',
                      style: TextStyle(color: ink, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Grooves extends CustomPainter {
  const _Grooves();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * .003;
    for (var i = 0; i < 19; i++) {
      paint.color = i % 6 == 0
          ? const Color(0x40ffffff)
          : const Color(0x60000000);
      canvas.drawCircle(
        size.center(Offset.zero),
        size.width * (.322 + i * .0095),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Grooves oldDelegate) => false;
}

class _MusicArtPainter extends CustomPainter {
  _MusicArtPainter({
    required this.clock,
    required this.progress,
    required this.duration,
    required this.accent,
    required this.tape,
    required this.playing,
    required this.guide,
  }) : super(repaint: tape ? Listenable.merge([clock, progress]) : clock);

  final Animation<double> clock;
  final ValueListenable<int> progress;
  final int duration;
  final Color accent;
  final bool tape;
  final bool playing;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final center = tape
        ? Offset(width / 2, width * .365)
        : size.center(Offset.zero);
    final phase = clock.value * 2 * math.pi;
    final paint = Paint()..color = accent;
    if (!tape) {
      paint
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width * .011;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      const step = 2 * math.pi / 72;
      final start = Offset(0, -.375 * width);
      final end = Offset(0, -.495 * width);
      for (int i = 0; i < 72; i++) {
        final a = i * step;
        final level = playing
            ? .5 +
                  .28 * math.sin(4 * a + 2 * phase) +
                  .15 * math.sin(9 * a - 3 * phase) +
                  .07 * math.cos(17 * a + 5 * phase)
            : .08;
        canvas.drawLine(start, end, paint..color = guide);
        canvas.drawLine(
          start,
          Offset(0, -(.395 + .1 * level) * width),
          paint..color = accent.withValues(alpha: .55 + .45 * level),
        );
        canvas.rotate(step);
      }
      canvas.restore();
      return;
    }
    final shell = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(width * .04),
    );
    canvas.save();
    canvas.clipRRect(shell);
    final trim = Path()
      ..moveTo(width * .1, size.height)
      ..lineTo(width * .17, width * .515)
      ..lineTo(width * .83, width * .515)
      ..lineTo(width * .9, size.height)
      ..close();
    canvas.drawPath(trim, paint..color = const Color(0xec202024));
    for (final x in const [.04, .96]) {
      for (final y in const [.04, .59]) {
        final screw = Offset(x * width, y * width);
        canvas.drawCircle(
          screw,
          width * .018,
          paint..color = const Color(0xffd8d8d6),
        );
        canvas.drawLine(
          screw.translate(-width * .01, 0),
          screw.translate(width * .01, 0),
          paint
            ..color = const Color(0xff262627)
            ..strokeWidth = width * .006,
        );
      }
    }
    for (final x in const [.24, .36, .64, .76]) {
      canvas.drawCircle(
        Offset(x * width, width * .58),
        width * .026,
        paint..color = const Color(0xff09090b),
      );
    }
    canvas.restore();
    final played = duration <= 0
        ? 0.0
        : (progress.value / duration).clamp(0.0, 1.0);
    final window = Rect.fromCenter(
      center: center,
      width: width * .72,
      height: width * .24,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(window, Radius.circular(width * .12)),
      paint..color = const Color(0xe8141418),
    );
    for (var i = 0; i <= 10; i++) {
      final x = width * (.4 + i * .02);
      canvas.drawLine(
        Offset(x, center.dy),
        Offset(x, center.dy - width * (i % 5 == 0 ? .04 : .02)),
        paint
          ..color = const Color(0xffe0ded7)
          ..strokeWidth = width * .004,
      );
    }
    canvas.drawCircle(
      Offset(width * (.4 + .2 * played), center.dy + .024 * width),
      width * .011,
      paint..color = accent,
    );
    for (final side in [-1, 1]) {
      final reel = center.translate(side * width * .235, 0);
      final fill = side > 0 ? played : 1 - played;
      canvas.drawCircle(
        reel,
        width * (.065 + fill * .045),
        paint..color = accent,
      );
      canvas.drawCircle(
        reel,
        width * .054,
        paint..color = const Color(0xff1d1e22),
      );
      paint.color = const Color(0xfffaf8ef);
      for (var i = 0; i < 6; i++) {
        final angle =
            i * math.pi / 3 +
            phase * 2 +
            side * math.sin(phase) * (.5 - played);
        canvas.drawCircle(
          reel + Offset.fromDirection(angle, width * .036),
          width * .009,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_MusicArtPainter old) =>
      old.accent != accent ||
      old.tape != tape ||
      old.playing != playing ||
      old.guide != guide ||
      old.duration != duration ||
      old.progress != progress ||
      old.clock != clock;
}
