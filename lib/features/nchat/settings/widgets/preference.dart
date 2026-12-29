import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import '../security/device_protection.dart';
import '../configuration/schema.dart';

Future<bool> applySettings(
  BuildContext context,
  Map<String, dynamic> changes, {
  String? room,
}) async {
  final l = AppLocalizations.of(context);
  final settings = NChatSettings.instance;
  final owner = settings.owner;
  final saved = await settings.update(changes, room: room);
  if (!saved && owner == settings.owner) _notifyFailure(l, settings);
  return saved;
}

void _notifyFailure(AppLocalizations loc, NChatSettings settings) {
  final error = settings.syncError;
  AppNotification.error(error == null
      ? loc.nchatAccountSaveFailed
      : novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed));
}

class NChatSettingsSync extends StatelessWidget {
  const NChatSettingsSync({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = NChatSettings.instance;
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        if (settings.waitingToSync && settings.syncError == null) {
          return Semantics(
            liveRegion: true,
            child: NChatSettingsRow(
              label: l.nsOfflinePending,
              trailing: AppIconButton(
                icon: AppIcons.refresh,
                tooltip: l.retry,
                onPressed: settings.resume,
              ),
            ),
          );
        }
        return NovaSyncIndicator(
          syncing: settings.syncing,
          error: settings.syncError,
          fallback: settings.canRetry ? l.nsSettingsSyncFailed :
              settings.syncRejected ? l.nsOfflineFailed : l.nchatAccountSaveFailed,
          onRetry: settings.canRetry ? settings.resume : null,
        );
      },
    );
  }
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
                  const NChatSettingsSync(),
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
                        final settings = NChatSettings.instance;
                        final owner = settings.owner;
                        if (!await AppDialog.confirm(
                              context,
                              title: l.ncResetDefault,
                              body: l.nsResetBody,
                              confirmLabel: l.ncResetDefault,
                              cancelLabel: l.ncCancel,
                            ) ||
                            !context.mounted)
                          return;
                        if (owner != settings.owner) return;
                        final ok = await settings.reset(
                          keys.where((k) =>
                              (k != 'hidePreview' || !DeviceProtection.instance.protected) &&
                              (room == null || PreferenceSchema.room.contains(k))),
                          room: room,
                        );
                        if (owner != settings.owner) return;
                        if (ok && !settings.syncing) {
                          AppNotification.success(l.nchatAccountSaved);
                        } else if (!ok) {
                          _notifyFailure(l, settings);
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
    this.visibilityFlag,
    super.key,
  });
  final String id, label;
  final String? room;
  final Map<Object, String>? options;
  final String? visibilityFlag;

  @override
  Widget build(BuildContext context) {
    final settings = NChatSettings.instance;
    final protection = DeviceProtection.instance;
    final visibility = visibilityFlag;
    final changes = settings.changes(id);
    Object? selected() => visibility != null && !settings.flag(visibility)
        ? 'nobody'
        : settings.value(id, room: room);
    return SettingsAnchor(
      id: id,
      child: ListenableBuilder(
        listenable: visibility != null
            ? Listenable.merge([changes, settings.changes(visibility)])
            : id == 'hidePreview'
            ? Listenable.merge([changes, protection])
            : changes,
        builder: (context, _) {
          if (id == 'hidePreview' && protection.protected) {
            return NChatSettingsToggle(label: label, value: true, onChanged: null);
          }
          final value = selected();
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
                final owner = settings.owner;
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
                if (result == null || result == value || !context.mounted ||
                    owner != settings.owner) return;
                if (selected() != value) {
                  AppNotification.warning(AppLocalizations.of(context).nciChanged);
                  return;
                }
                await applySettings(context, {
                  id: result,
                  if (visibility != null) visibility: result != 'nobody',
                }, room: room);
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
