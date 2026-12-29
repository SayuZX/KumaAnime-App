import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Only this subtree interpolates between provider position reports. A drag
/// previews a local time; it never seeks the decoder until the user releases.
class MusicSeekBar extends StatefulWidget {
  const MusicSeekBar({super.key, required this.music, this.compact = false});
  final bool compact;
  final MusicController music;

  @override
  State<MusicSeekBar> createState() => _MusicSeekBarState();
}

class _MusicSeekBarState extends State<MusicSeekBar> {
  double? _drag;
  int? _pending;
  Timer? _seekTimeout;
  late int _last = widget.music.position.value;

  @override
  void dispose() {
    _seekTimeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final prefs = music.preferences;
    final (track, speed, rates) = context.select(
      (MusicController m) => (m.current, m.speed, m.speeds),
    );
    final id = Localizations.localeOf(context).languageCode == 'id';
    String rateLabel(double rate) {
      final number = rate == rate.round() ? '${rate.round()}' : '$rate';
      return '${id ? number.replaceFirst('.', ',') : number}×';
    }

    final (duration, playing, enabled, offset) = context.select(
      (MusicController m) => (
        m.duration,
        m.playing,
        !m.failed && !m.loading && m.duration > 0,
        m.lyricsOffsetMs,
      ),
    );
    final total = math.max(duration, 1).toDouble();
    final colors = context.appColors;
    final timeStyle = colors.typography.caption.copyWith(
      color: colors.text.withValues(alpha: .84),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final motion = !AppAnimations.disabled(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        prefs,
        music.position,
        music.lyricsNotifier,
      ]),
      builder: (context, _) {
        final position = music.position.value;
        final elapsed = position - _last;
        final target = _pending;
        if (track?.isYouTube == true) {
          if (elapsed != 0 || !enabled) _pending = null;
        } else if (target != null &&
            (music.failed || (position - target).abs() <= 1500)) {
          _pending = null;
          _seekTimeout?.cancel();
        }
        if (!enabled) _drag = null;
        _last = position;
        final value = (_drag ?? _pending?.toDouble() ?? position.toDouble())
            .clamp(0.0, total);
        final interpolate =
            motion &&
            playing &&
            _drag == null &&
            _pending == null &&
            elapsed > 0 &&
            elapsed <= 2100;
        final lyrics = music.lyricsNotifier.value;
        final line = _drag != null && prefs.scrubLyrics && lyrics != null
            ? lyrics.activeLineIndex(value.round(), offsetMs: offset)
            : -1;
        final time = Text(
          duration <= 0
              ? '–:––'
              : prefs.remainingTime
              ? '−${musicTime((duration - value.round()) ~/ 1000)}'
              : musicTime(duration ~/ 1000),
          style: timeStyle,
        );
        return Column(
          children: [
            RepaintBoundary(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: _drag == null ? 5 : 7,
                  activeTrackColor: colors.text,
                  inactiveTrackColor: colors.text.withValues(alpha: .22),
                  thumbColor: colors.text,
                  overlayColor: colors.text.withValues(alpha: .10),
                  thumbShape: RoundSliderThumbShape(
                    enabledThumbRadius: _drag == null ? 3 : 8,
                  ),
                ),
                child: SizedBox(
                  height: widget.compact ? 40 : 48,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: value),
                    duration: interpolate
                        ? Duration(
                            milliseconds: (elapsed / music.speed).round().clamp(
                              1,
                              1000,
                            ),
                          )
                        : Duration.zero,
                    builder: (context, progress, _) => SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackShape: prefs.wavySeek && _drag == null && enabled
                            ? _WaveTrack(motion ? progress * math.pi / 800 : 0)
                            : const RoundedRectSliderTrackShape(),
                      ),
                      child: Slider(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        value: progress.clamp(0.0, total),
                        max: total,
                        semanticFormatterCallback: (v) =>
                            musicTime(v.round() ~/ 1000),
                        onChanged: enabled
                            ? (v) => setState(() => _drag = v)
                            : null,
                        onChangeEnd: (v) {
                          final target = v.round();
                          setState(() {
                            _drag = null;
                            _pending = target;
                          });
                          _seekTimeout?.cancel();
                          _seekTimeout = Timer(const Duration(seconds: 2), () {
                            if (_pending != null)
                              setState(() => _pending = null);
                          });
                          prefs.feedback();
                          music.seek(target);
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  Text(musicTime(value.round() ~/ 1000), style: timeStyle),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: line < 0
                          ? TextButton.icon(
                              onPressed: track == null
                                  ? null
                                  : () async {
                                      if (rates.length < 2)
                                        return openTrackSource(context, track);
                                      final rate =
                                          await AppBottomSheet.choose<double>(
                                            context,
                                            title: id
                                                ? 'Kecepatan pemutaran'
                                                : 'Playback speed',
                                            choices: {
                                              for (final rate in rates)
                                                rate: rateLabel(rate),
                                            },
                                            selected: speed,
                                          );
                                      if (context.mounted &&
                                          music.current == track &&
                                          rate != null)
                                        music.setSpeed(rate);
                                    },
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                foregroundColor: colors.text,
                              ),
                              icon: const Icon(
                                Icons.graphic_eq_rounded,
                                size: 16,
                              ),
                              label: Text(
                                '${track?.isYouTube == true ? 'YouTube' : 'Audius'}${rates.length > 1 ? ' · ${rateLabel(speed)}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: timeStyle,
                              ),
                            )
                          : Text(
                              lyrics!.syncedLines[line].text,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: timeStyle.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                  if (track?.isAudius == true)
                    InkWell(
                      onTap: duration <= 0
                          ? null
                          : () => prefs.remainingTime = !prefs.remainingTime,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: Center(child: time),
                      ),
                    )
                  else
                    time,
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _WaveTrack extends SliderTrackShape with BaseSliderTrackShape {
  const _WaveTrack(this.phase);
  final double phase;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final rtl = textDirection == TextDirection.rtl;
    final start = rtl ? rect.right : rect.left;
    final end = rtl ? rect.left : rect.right;
    final y = thumbCenter.dy;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = rect.height
      ..strokeCap = StrokeCap.round
      ..color = sliderTheme.inactiveTrackColor!;
    context.canvas.drawLine(thumbCenter, Offset(end, y), paint);
    final length = (thumbCenter.dx - start).abs();
    final wave = Path()..moveTo(start, y);
    for (double x = 2; x < length; x += 2) {
      final amplitude = math.min(4.0, math.min(x, length - x));
      wave.lineTo(
        start + (rtl ? -x : x),
        y + amplitude * math.sin(x * math.pi / 14 - phase),
      );
    }
    wave.lineTo(thumbCenter.dx, y);
    context.canvas.drawPath(wave, paint..color = sliderTheme.activeTrackColor!);
  }
}
