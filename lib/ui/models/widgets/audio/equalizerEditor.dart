import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:provider/provider.dart';

class EqualizerEditor extends StatelessWidget {
  final bool compact;
  const EqualizerEditor({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final fx = context.watch<AudioFxService>();
    final settings = fx.current;
    final centers = FxBands.centersFor(settings.bandCount);
    final height = compact ? 150.0 : 220.0;
    final bandWidth = compact ? 34.0 : 44.0;
    final active = settings.enabled && fx.supportsEffect('equalizer');

    return Opacity(
      opacity: active ? 1.0 : 0.4,
      child: IgnorePointer(
        ignoring: !active,
        child: SizedBox(
          height: height + 36,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth = settings.bandCount * bandWidth;
              final fits = totalWidth <= constraints.maxWidth;
              final row = Row(
                mainAxisAlignment: fits
                    ? MainAxisAlignment.spaceEvenly
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: List.generate(settings.bandCount, (i) {
                  return _BandSlider(
                    width: bandWidth,
                    height: height,
                    label: FxBands.labelFor(centers[i]),
                    value: i < settings.bandGainsDb.length
                        ? settings.bandGainsDb[i]
                        : 0,
                    onChanged: (v) => fx.setBandGain(i, v),
                  );
                }),
              );
              if (fits) return row;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: row,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BandSlider extends StatelessWidget {
  final double width;
  final double height;
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _BandSlider({
    required this.width,
    required this.height,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value.abs() < 0.05 ? '0' : value.toStringAsFixed(0),
            style: TextStyle(
              color: value.abs() < 0.05
                  ? palette.textSub
                  : palette.accent,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(
            height: height,
            child: RotatedBox(
              quarterTurns: -1,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 7),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                  activeTrackColor: palette.accent,
                  inactiveTrackColor:
                      palette.textSub.withValues(alpha: 0.25),
                  thumbColor: palette.accent,
                ),
                child: Slider(
                  value: value.clamp(-12.0, 12.0),
                  min: -12,
                  max: 12,
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(color: palette.textSub, fontSize: 10),
          ),
        ],
      ),
    );
  }
}
