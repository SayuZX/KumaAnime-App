import 'package:flutter/foundation.dart' show listEquals;
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import 'appearance_config.dart';
import 'appearance_draft.dart';
import 'color_picker.dart';

class EditorControls {
  const EditorControls(this.context, this.draft);
  final BuildContext context;
  final AppearanceDraft draft;
  AppLocalizations get loc => AppLocalizations.of(context);

  Widget group(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sectionGap),
    child: NChatSettingsSection(label: title, children: children),
  );

  Widget reset(String key, String title) => IconButton(
    tooltip: loc.naResetField(title),
    icon: const AppIcon(AppIcons.refresh, size: AppIconSize.sm),
    onPressed: () => draft.change(key, null),
  );

  Widget _withReset(String key, String title, Widget child) => Row(
    children: [
      Expanded(child: child),
      reset(key, title),
    ],
  );

  Widget choice<T extends Object>(
    String key,
    String title,
    Map<T, String> options, {
    ValueChanged<T>? onChosen,
  }) {
    final current = draft.get<T>(key);
    return _withReset(
      key,
      title,
      NChatSettingsRow(
        label: title,
        value: options[current],
        onTap: () async {
          final result = await AppBottomSheet.choose<T>(
            context,
            title: title,
            choices: options,
            selected: current,
          );
          if (!context.mounted || result == null) return;
          if (onChosen != null) {
            onChosen(result);
          } else {
            draft.change(key, result);
          }
        },
      ),
    );
  }

  Widget toggle(String key, String title) => _withReset(
    key,
    title,
    NChatSettingsToggle(
      label: title,
      value: draft.get<bool>(key),
      onChanged: (v) => draft.change(key, v),
    ),
  );

  Widget slider(
    String key,
    String title, {
    bool percent = false,
    int? inherited,
  }) {
    final raw = draft.get<int>(key);
    final range =
        AppearanceConfig.ranges[key] ??
        AppearanceConfig.wallRanges[key.split('.').last]!;
    final current = raw == 0 && inherited != null ? inherited : raw;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final format = percent
        ? NumberFormat.percentPattern(locale)
        : NumberFormat.decimalPattern(locale);
    final text = format.format(percent ? current / 100 : current);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: AppSpacing.lg),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: context.appColors.typography.body),
              ),
              Text(text, style: context.appColors.typography.bodyStrong),
              reset(key, title),
            ],
          ),
          Semantics(
            label: title,
            child: Slider(
              min: range.$1.toDouble(),
              max: range.$2.toDouble(),
              divisions: range.$2 - range.$1,
              label: text,
              value: current.toDouble(),
              onChanged: (v) => draft.change(key, v.round()),
            ),
          ),
        ],
      ),
    );
  }

  Widget color(String key, String title, Color fallback) {
    final value = draft.get<int>(key);
    final shade = value == 0 ? fallback : Color(value);
    return _withReset(
      key,
      title,
      NChatSettingsRow(
        label: title,
        value: value == 0 ? loc.naAuto : '#${colorHex(shade)}',
        trailing: Container(
          width: AppSpacing.xxxl,
          height: AppSpacing.xxxl,
          decoration: BoxDecoration(
            color: shade,
            shape: BoxShape.circle,
            border: Border.all(color: context.appColors.strokeStrong),
          ),
        ),
        onTap: () async {
          final result = await AppBottomSheet.show<ColorSelection>(
            context,
            title: title,
            child: AppearanceColorPicker(
              color: shade,
              palette: draft.library.palette,
            ),
          );
          if (result == null || !context.mounted) return;
          if (!listEquals(result.palette, draft.library.palette)) {
            try {
              draft.updateLibrary(palette: result.palette);
            } on FormatException {
              AppNotification.error(loc.naLibraryFull);
              return;
            }
          }
          draft.change(key, result.color);
        },
      ),
    );
  }
}
