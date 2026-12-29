import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import '../configuration/schema.dart';

Future<bool> applySettings(
  BuildContext context,
  Map<String, dynamic> changes, {
  String? room,
}) async {
  final l = AppLocalizations.of(context);
  final saved = await NChatSettings.instance.update(changes, room: room);
  if (!saved) AppNotification.error(l.ncActionFailed);
  return saved;
}

class SettingsPanel extends StatelessWidget {
  const SettingsPanel({
    super.key,
    required this.title,
    required this.children,
    required this.keys,
    this.room,
  });
  final String title;
  final String? room;
  final List<Widget> children;
  final Iterable<String> keys;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: title),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
                vertical: AppSpacing.sectionGap,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (room != null)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppSpacing.sectionGap,
                      ),
                      child: Text(l.nsOverrideHint, style: NChatText.helper),
                    ),
                  for (final child in children)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppSpacing.sectionGap,
                      ),
                      child: RepaintBoundary(child: child),
                    ),
                  if (keys.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        if (!await AppDialog.confirm(
                              context,
                              title: l.ncResetDefault,
                              body: l.nsResetBody,
                              confirmLabel: l.ncResetDefault,
                              cancelLabel: l.ncCancel,
                            ) ||
                            !context.mounted)
                          return;
                        final ok = await NChatSettings.instance.reset(
                          keys.where(
                            (k) =>
                                room == null ||
                                PreferenceSchema.room.contains(k),
                          ),
                          room: room,
                        );
                        if (ok) {
                          AppNotification.success(l.nchatAccountSaved);
                        } else {
                          AppNotification.error(l.ncActionFailed);
                        }
                      },
                      child: Text(
                        room == null ? l.ncResetDefault : l.nsInherit,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Preference extends StatelessWidget {
  const Preference(
    this.id,
    this.label, {
    this.room,
    this.options,
    super.key,
  });
  final String id, label;
  final String? room;
  final Map<Object, String>? options;

  @override
  Widget build(BuildContext context) {
    final settings = NChatSettings.instance;
    return SettingsAnchor(
      id: id,
      child: ValueListenableBuilder<int>(
        valueListenable: settings.changes(id),
        builder: (context, _, _) {
          final value = settings.value(id, room: room);
          final current = settings.overridden(id, room: room);
          final choices = options;
          Widget row;
          if (choices == null) {
            row = NChatSettingsToggle(
              label: label,
              value: value == true,
              onChanged: (next) =>
                  applySettings(context, {id: next}, room: room),
            );
          } else {
            row = NChatSettingsRow(
              label: label,
              value: choices[value],
              onTap: () async {
                final result = await AppBottomSheet.show<Object>(
                  context,
                  title: label,
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Builder(
                    builder: (sheet) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in choices.entries)
                          NChatSettingsChoice(
                            label: item.value,
                            selected: item.key == value,
                            onTap: () => Navigator.pop(sheet, item.key),
                          ),
                      ],
                    ),
                  ),
                );
                if (result != null && result != value && context.mounted)
                  await applySettings(context, {id: result}, room: room);
              },
            );
          }
          if (room == null || !current) return row;
          return Row(
            children: [
              Expanded(child: row),
              AppIconButton(
                tooltip: '${AppLocalizations.of(context).nsInherit}: $label',
                onPressed: () => applySettings(context, {id: null}, room: room),
                icon: AppIcons.refresh,
                iconSize: AppIconSize.sm,
                color: context.appColors.textSub,
              ),
            ],
          );
        },
      ),
    );
  }
}

List<Widget> switches(Map<String, String> items, {String? room}) => [
  for (final item in items.entries)
    if (room == null || PreferenceSchema.room.contains(item.key))
      Preference(item.key, item.value, room: room),
];
