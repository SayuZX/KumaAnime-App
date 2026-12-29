import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/buttons/chips.dart';
import 'package:kumaanime/core/ui/buttons/app_button.dart';
import 'package:kumaanime/core/ui/buttons/app_icon_button.dart';
import 'package:kumaanime/core/ui/surfaces/app_surface.dart';

class AppSliderCard extends StatefulWidget {
  const AppSliderCard({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onReset,
    required this.resetLabel,
    this.chipLabel = '',
    required this.formatValue,
  });

  final String title;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;
  final String resetLabel;
  final String chipLabel;
  final String Function(double) formatValue;

  @override
  State<AppSliderCard> createState() => _AppSliderCardState();
}

class _AppSliderCardState extends State<AppSliderCard> {
  double? _drag;

  static const int _divisions = 20;

  void _step(double direction) {
    final span = widget.max - widget.min;
    if (span <= 0) return;
    final delta = (span / _divisions) * direction;
    final next = (widget.value + delta).clamp(widget.min, widget.max);
    if (next == widget.value) return;
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final current = (_drag ?? widget.value).clamp(widget.min, widget.max);
    final valueLabel = widget.formatValue(current);
    return AppSurface(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Text(widget.title, style: palette.typography.bodyStrong),
                    if (widget.chipLabel.isNotEmpty)
                      FluentPill(
                        label: widget.chipLabel,
                        color: palette.accent,
                      ),
                  ],
                ),
              ),
              if (valueLabel.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.sm),
                Text(
                  valueLabel,
                  style: palette.typography.bodyStrong.copyWith(
                    color: palette.accent,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              _StepButton(
                plus: false,
                enabled: current > widget.min,
                onTap: () => _step(-1),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: palette.accent,
                    inactiveTrackColor: palette.textSub.withValues(alpha: 0.22),
                    thumbColor: palette.accent,
                    overlayColor: palette.accent.withValues(alpha: 0.12),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 8,
                    ),
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                  ),
                  child: Slider(
                    value: current,
                    label: valueLabel.isEmpty ? null : valueLabel,
                    min: widget.min,
                    max: widget.max,
                    divisions: _divisions,
                    onChanged: (value) => setState(() => _drag = value),
                    onChangeEnd: (value) {
                      setState(() => _drag = null);
                      if (value != widget.value) widget.onChanged(value);
                    },
                  ),
                ),
              ),
              _StepButton(
                plus: true,
                enabled: current < widget.max,
                onTap: () => _step(1),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            width: double.infinity,
            child: AppButton.subtle(
              label: widget.resetLabel,
              onPressed: widget.onReset,
              expand: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.plus,
    required this.enabled,
    required this.onTap,
  });

  final bool plus;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: plus ? Icons.add_rounded : Icons.remove_rounded,
      tooltip: plus ? '+' : '−',
      tonal: true,
      size: 40,
      onPressed: enabled ? onTap : null,
    );
  }
}
