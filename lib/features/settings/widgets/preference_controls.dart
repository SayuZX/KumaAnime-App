import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:material_ui/material_ui.dart';

class PreferenceSlider extends StatefulWidget {
  const PreferenceSlider({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onCommit,
    this.divisions,
  });

  final Object icon;
  final String title;
  final double value;
  final double min;
  final double max;
  final String unit;
  final int? divisions;
  final Future<void> Function(int) onCommit;

  @override
  State<PreferenceSlider> createState() => _PreferenceSliderState();
}

class _PreferenceSliderState extends State<PreferenceSlider> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final value = (_drag ?? widget.value).clamp(widget.min, widget.max);
    return FluentSliderTile(
      icon: widget.icon,
      title: widget.title,
      value: value,
      valueLabel: '${value.round()}${widget.unit}',
      min: widget.min,
      max: widget.max,
      divisions: widget.divisions ?? (widget.max - widget.min).round(),
      onChanged: (v) => setState(() => _drag = v),
      onChangeEnd: (v) async {
        try {
          await widget.onCommit(v.round());
        } finally {
          if (mounted && _drag == v) setState(() => _drag = null);
        }
      },
    );
  }
}

class PreferenceChoice extends StatelessWidget {
  const PreferenceChoice({
    super.key,
    required this.icon,
    required this.title,
    required this.selected,
    required this.choices,
    required this.onChanged,
    this.tone,
    this.description,
    this.sheetTitle,
  });

  final Object icon;
  final String title;
  final String selected;
  final Map<String, String> choices;
  final ValueChanged<String> onChanged;
  final Color? tone;
  final String? description;
  final String? sheetTitle;

  @override
  Widget build(BuildContext context) {
    final value = choices[selected] ?? selected;
    return SettingsRow(
      title: title,
      detail: description == null ? value : '$value · $description',
      icon: icon,
      tone: tone,
      onTap: () async {
        final next = await AppBottomSheet.choose<String>(
          context,
          title: sheetTitle ?? title,
          choices: choices,
          selected: selected,
        );
        if (next != null && next != selected && context.mounted)
          onChanged(next);
      },
    );
  }
}
