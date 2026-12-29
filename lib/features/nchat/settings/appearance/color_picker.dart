import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import 'appearance_config.dart';

String colorHex(Color color) => (color.toARGB32() & 0xffffff)
    .toRadixString(16)
    .padLeft(6, '0')
    .toUpperCase();

class ColorSelection {
  const ColorSelection(this.color, this.palette);
  final int color;
  final List<int> palette;
}

class AppearanceColorPicker extends StatefulWidget {
  const AppearanceColorPicker({
    super.key,
    required this.color,
    required this.palette,
  });
  final Color color;
  final List<int> palette;

  @override
  State<AppearanceColorPicker> createState() => _PickerState();
}

class _PickerState extends State<AppearanceColorPicker> {
  late Color _color = widget.color;
  late final _hex = TextEditingController(text: colorHex(_color));
  late final _palette = [...widget.palette];
  bool _valid = true;

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _select(Color color) {
    setState(() {
      _color = color;
      _hex.text = colorHex(color);
      _valid = true;
    });
  }

  void _input(String text) {
    final code = text.trim().replaceFirst(RegExp('^#'), '');
    final rgb = code.length == 6 ? int.tryParse(code, radix: 16) : null;
    setState(() {
      _valid = rgb != null;
      if (rgb != null) _color = Color(rgb | 0xff000000);
    });
  }

  Widget _channel(String label, int shift) {
    final value = (_color.toARGB32() >> shift) & 0xff;
    return Row(
      children: [
        SizedBox(width: AppSpacing.xxxl, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            max: 255,
            divisions: 255,
            label: '$value',
            semanticFormatterCallback: (v) => '$label ${v.round()}',
            onChanged: (v) => _select(
              Color(
                (_color.toARGB32() & ~(255 << shift)) | (v.round() << shift),
              ),
            ),
          ),
        ),
        SizedBox(
          width: AppSpacing.touchTarget,
          child: Text('$value', textAlign: TextAlign.end),
        ),
      ],
    );
  }

  Widget _swatch(Color color) {
    final selected = color.toARGB32() == _color.toARGB32();
    return Semantics(
      selected: selected,
      button: true,
      label: '#${colorHex(color)}',
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _select(color),
        child: SizedBox.square(
          dimension: AppSpacing.touchTarget,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: context.appColors.strokeStrong),
              ),
              child: selected
                  ? Center(
                      child: AppIcon(
                        AppIcons.tick02,
                        color: AppColors.foreground(color),
                      ),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final argb = _color.toARGB32();
    final saved = _palette.contains(argb);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _hex,
                autocorrect: false,
                enableSuggestions: false,
                textDirection: TextDirection.ltr,
                onChanged: _input,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[a-fA-F0-9#]')),
                  LengthLimitingTextInputFormatter(7),
                ],
                decoration: InputDecoration(
                  labelText: loc.naHex,
                  errorText: _valid ? null : loc.naInvalidHex,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            _swatch(_color),
          ],
        ),
        _channel(loc.naRed, 16),
        _channel(loc.naGreen, 8),
        _channel(loc.naBlue, 0),
        Wrap(
          children: [
            for (final color in [
              colors.accent,
              colors.iris,
              colors.sky,
              colors.success,
              colors.peach,
              colors.danger,
              colors.layer,
              colors.text,
              Colors.black,
              Colors.white,
            ])
              _swatch(color),
          ],
        ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(loc.naPalette, style: colors.typography.bodyStrong),
            ),
            IconButton(
              tooltip: saved ? loc.naRemoveColor : loc.naAddColor,
              onPressed:
                  !_valid ||
                      (!saved && _palette.length >= AppearanceConfig.maxPalette)
                  ? null
                  : () => setState(() {
                      if (saved) {
                        _palette.remove(argb);
                      } else {
                        _palette.add(argb);
                      }
                    }),
              icon: AppIcon(saved ? AppIcons.delete02 : AppIcons.add01),
            ),
          ],
        ),
        if (_palette.isNotEmpty)
          Wrap(children: [for (final value in _palette) _swatch(Color(value))]),
        const SizedBox(height: AppSpacing.sm),
        FilledButton(
          onPressed: !_valid
              ? null
              : () => Navigator.pop(context, ColorSelection(argb, _palette)),
          child: Text(loc.naUseColor),
        ),
      ],
    );
  }
}
