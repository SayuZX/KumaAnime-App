import 'dart:math' as math;

import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart'
    show roomMotion;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

final _timeFormats = <String, (NumberFormat, NumberFormat)>{};

String voiceTime(AppLocalizations loc, Duration duration) {
  final locale = loc.localeName;
  final formats = _timeFormats.putIfAbsent(
    locale,
    () => (NumberFormat('0', locale), NumberFormat('00', locale)),
  );
  return loc.ncvTime(
    formats.$1.format(duration.inMinutes),
    formats.$2.format(duration.inSeconds.remainder(60)),
  );
}

class VoiceWaveform extends StatefulWidget {
  const VoiceWaveform({
    super.key,
    required this.samples,
    required this.foreground,
    required this.duration,
    required this.position,
    required this.onSeek,
    required this.animate,
  });

  final List<int> samples;
  final Color foreground;
  final Duration duration;
  final Duration position;
  final ValueChanged<double>? onSeek;
  final bool animate;

  @override
  State<VoiceWaveform> createState() => _VoiceWaveformState();
}

class _VoiceWaveformState extends State<VoiceWaveform> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final length = widget.duration.inMilliseconds;
    final progress =
        _drag ??
        (length <= 0
            ? 0.0
            : (widget.position.inMilliseconds / length).clamp(0.0, 1.0));
    final enabled = widget.onSeek != null && length > 0;
    final animate =
        widget.animate && _drag == null && roomMotion(context) != Duration.zero;
    return SizedBox(
      height: AppSpacing.touchTarget,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            top: AppSpacing.md,
            bottom: AppSpacing.md,
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: progress),
                duration: animate ? NChatTokens.fast : Duration.zero,
                builder: (context, value, _) => CustomPaint(
                  painter: VoiceWavePainter(
                    samples: widget.samples,
                    played: NChatTokens.accent,
                    base: widget.foreground.withValues(alpha: .55),
                    progress: value,
                    rtl: Directionality.of(context) == TextDirection.rtl,
                  ),
                ),
              ),
            ),
          ),
          if (enabled)
            Semantics(
              label: loc.ncvSeek,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 0,
                  trackShape: const RectangularSliderTrackShape(),
                  thumbShape: SliderComponentShape.noThumb,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  overlayColor: NChatTokens.accentSoft,
                ),
                child: Slider(
                  padding: EdgeInsets.zero,
                  value: progress,
                  semanticFormatterCallback: (value) =>
                      voiceTime(loc, widget.duration * value),
                  onChanged: (value) => setState(() => _drag = value),
                  onChangeEnd: (value) {
                    setState(() => _drag = null);
                    widget.onSeek?.call(value);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class VoiceWavePainter extends CustomPainter {
  const VoiceWavePainter({
    required this.samples,
    required this.base,
    required this.played,
    required this.progress,
    required this.rtl,
    this.live = false,
  });

  final List<int> samples;
  final Color base;
  final Color played;
  final double progress;
  final bool rtl;
  final bool live;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final center = size.height / 2;
    final split = size.width * progress;
    final paint = Paint()
      ..strokeWidth = AppSpacing.xs / 2
      ..strokeCap = StrokeCap.round;
    if (samples.isEmpty) {
      canvas.drawLine(
        Offset(0, center),
        Offset(size.width, center),
        paint..color = base,
      );
      if (split > 0)
        canvas.drawLine(
          Offset(0, center),
          Offset(split, center),
          paint..color = played,
        );
      return;
    }
    final capacity = math.max(1, size.width ~/ AppSpacing.xs);
    final count = live ? math.min(samples.length, capacity) : capacity;
    final pitch = size.width / capacity;
    for (var i = 0; i < count; ++i) {
      final x = (i + .5) * pitch;
      final index = live
          ? samples.length - count + i
          : i * samples.length ~/ count;
      final height = (center - 1) * samples[index].clamp(0, 100) / 100;
      paint.color = x <= split ? played : base;
      canvas.drawLine(
        Offset(x, center - height),
        Offset(x, center + height),
        paint,
      );
    }
    if (!live && progress > 0 && progress < 1) {
      canvas.drawCircle(
        Offset(split, center),
        AppSpacing.xs,
        paint..color = played,
      );
    }
  }

  @override
  bool shouldRepaint(VoiceWavePainter old) =>
      live ||
      old.samples != samples ||
      old.base != base ||
      old.played != played ||
      old.progress != progress ||
      old.rtl != rtl;
}
