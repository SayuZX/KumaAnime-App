import 'dart:io';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'location_copy.dart';

Future<int?> confirmLiveLocation(BuildContext context, String audience) =>
    AppBottomSheet.show<int>(
      context,
      child: _DurationChoice(audience: audience),
    );

class _DurationChoice extends StatefulWidget {
  const _DurationChoice({required this.audience});
  final String audience;

  @override
  State<_DurationChoice> createState() => _DurationChoiceState();
}

class _DurationChoiceState extends State<_DurationChoice> {
  int? _selected = 15;
  final _custom = TextEditingController();

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final minutes = _selected ?? int.tryParse(_custom.text.trim());
    final valid = minutes != null && minutes >= 1 && minutes <= 480;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(loc.liveAction, style: colors.typography.title),
        const SizedBox(height: AppSpacing.sm),
        Text(
          loc.locationTo(widget.audience),
          style: colors.typography.bodyStrong,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          Platform.isAndroid ? loc.liveBackground : loc.liveOnlyOpen,
          style: colors.typography.bodySub,
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final value in <int?>[15, 60, 480, null])
              ChoiceChip(
                selected: value == _selected,
                label: Text(
                  value == null ? loc.naCustom : loc.liveMinutes(value),
                ),
                onSelected: (_) => setState(() => _selected = value),
              ),
          ],
        ),
        if (_selected == null)
          AppTextField(
            controller: _custom,
            label: loc.liveCustom,
            hint: '1–480',
            maxLength: 3,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            errorText: _custom.text.isNotEmpty && !valid
                ? loc.liveCustom
                : null,
          ),
        const SizedBox(height: AppSpacing.lg),
        AppButton.primary(
          label: valid
              ? '${loc.roomShare} · ${loc.liveMinutes(minutes)}'
              : loc.liveAction,
          onPressed: valid ? () => Navigator.pop(context, minutes) : null,
        ),
        AppButton.text(
          label: loc.ncCancel,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
