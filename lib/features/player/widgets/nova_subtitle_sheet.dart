import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/animations/animations.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/models/player_models.dart';

/// Subtitle track picker + real-time appearance & sync customization sheet.
class NovaSubtitleSheet extends StatefulWidget {
  const NovaSubtitleSheet({
    super.key,
    required this.tracks,
    required this.initialStyle,
    required this.onSelectTrack,
    required this.onStyleChanged,
  });

  final List<NovaSubtitleTrack> tracks;
  final NovaSubtitleStyle initialStyle;
  final ValueChanged<NovaSubtitleTrack> onSelectTrack;
  final ValueChanged<NovaSubtitleStyle> onStyleChanged;

  @override
  State<NovaSubtitleSheet> createState() => _NovaSubtitleSheetState();
}

class _NovaSubtitleSheetState extends State<NovaSubtitleSheet> {
  late NovaSubtitleStyle _style;
  late String _selectedTrackId;

  @override
  void initState() {
    super.initState();
    _style = widget.initialStyle;
    _selectedTrackId = widget.tracks
            .where((t) => t.isSelected)
            .map((t) => t.id)
            .firstOrNull ??
        '';
  }

  void _updateStyle(NovaSubtitleStyle next) {
    setState(() => _style = next);
    widget.onStyleChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Live subtitle preview card
        Container(
          height: 68,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF0A0D12),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppTokens.stroke),
          ),
          child: _style.enabled
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black
                        .withValues(alpha: _style.backgroundOpacity),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Nova Cinema Subtitles',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: _style.fontSize.clamp(12, 26),
                      fontWeight: FontWeight.w600,
                      shadows: _style.hasOutline
                          ? const [
                              Shadow(
                                color: Colors.black,
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                  ),
                )
              : Text(
                  'Subtitles hidden',
                  style: AppTypography.caption,
                ),
        ),
        const SizedBox(height: 14),
        if (widget.tracks.isNotEmpty) ...[
          Text('TRACKS', style: AppTypography.overline),
          const SizedBox(height: 8),
          for (final track in widget.tracks)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: AppPressable(
                onTap: () {
                  setState(() {
                    _selectedTrackId = track.id;
                    _style = _style.copyWith(enabled: !track.isOff);
                  });
                  widget.onSelectTrack(track);
                },
                selected: track.id == _selectedTrackId,
                pressedScale: 0.985,
                color: AppTokens.layer,
                borderColor: AppTokens.stroke,
                selectedBorderColor: AppTokens.accentBorder,
                borderRadius: BorderRadius.circular(AppRadius.md),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        track.label,
                        style: AppTypography.bodyStrong.copyWith(
                          color: track.id == _selectedTrackId
                              ? AppTokens.accent
                              : AppTokens.text,
                        ),
                      ),
                    ),
                    if (track.id == _selectedTrackId)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 20,
                        color: AppTokens.accent,
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
        ],
        Text('APPEARANCE & SYNC', style: AppTypography.overline),
        const SizedBox(height: 8),
        _SliderControl(
          label: 'Font size',
          valueLabel: '${_style.fontSize.round()} px',
          value: _style.fontSize.clamp(12, 32),
          min: 12,
          max: 32,
          onChanged: (v) => _updateStyle(_style.copyWith(fontSize: v)),
        ),
        _SliderControl(
          label: 'Background opacity',
          valueLabel: '${(_style.backgroundOpacity * 100).round()}%',
          value: _style.backgroundOpacity.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          onChanged: (v) =>
              _updateStyle(_style.copyWith(backgroundOpacity: v)),
        ),
        _SliderControl(
          label: 'Bottom offset',
          valueLabel: '${_style.bottomMargin.round()} px',
          value: _style.bottomMargin.clamp(8, 72),
          min: 8,
          max: 72,
          onChanged: (v) => _updateStyle(_style.copyWith(bottomMargin: v)),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                'Sync offset: ${_style.timeOffsetMs >= 0 ? '+' : ''}${_style.timeOffsetMs} ms',
                style: AppTypography.bodyStrong.copyWith(
                  fontSize: 13.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            AppPressable(
              onTap: () => _updateStyle(
                _style.copyWith(
                  timeOffsetMs: (_style.timeOffsetMs - 100).clamp(-3000, 3000),
                ),
              ),
              color: AppTokens.layer,
              borderColor: AppTokens.stroke,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text('-0.1s', style: AppTypography.caption),
            ),
            const SizedBox(width: 6),
            AppPressable(
              onTap: () => _updateStyle(
                _style.copyWith(
                  timeOffsetMs: (_style.timeOffsetMs + 100).clamp(-3000, 3000),
                ),
              ),
              color: AppTokens.layer,
              borderColor: AppTokens.stroke,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text('+0.1s', style: AppTypography.caption),
            ),
          ],
        ),
      ],
    );
  }
}

class _SliderControl extends StatelessWidget {
  const _SliderControl({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: AppTypography.bodySub),
            ),
            Text(
              valueLabel,
              style: AppTypography.caption.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: AppTokens.accent,
            inactiveTrackColor: AppTokens.strokeStrong,
            thumbColor: AppTokens.accent,
            trackHeight: 3,
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
