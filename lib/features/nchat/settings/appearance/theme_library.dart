import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import 'appearance_config.dart';
import 'appearance_draft.dart';
import 'editor_controls.dart';

class ThemeLibraryEditor extends StatelessWidget {
  const ThemeLibraryEditor({
    super.key,
    required this.draft,
    required this.onLoad,
  });
  final AppearanceDraft draft;
  final VoidCallback onLoad;

  Future<void> _name(
    BuildContext context, {
    String? source,
    bool duplicate = false,
  }) async {
    final loc = AppLocalizations.of(context);
    final label = source == null
        ? loc.naSaveTheme
        : duplicate
        ? loc.naDuplicate
        : loc.naRename;
    final name = (await AppDialog.input(
      context,
      title: label,
      hint: loc.naThemeName,
      initial: duplicate ? '' : source,
      confirmLabel: loc.ncSave,
    ))?.trim();
    if (!context.mounted || name == null || (name == source && !duplicate))
      return;
    final themes = {...draft.library.themes};
    if (!AppearanceLibrary.validName(name) || themes.containsKey(name)) {
      AppNotification.error(loc.naInvalidName);
      return;
    }
    final content = source == null
        ? AppearanceConfig.exportTheme(draft.values)
        : themes[source]!;
    if (source != null && !duplicate) themes.remove(source);
    themes[name] = content;
    try {
      draft.updateLibrary(themes: themes);
    } on FormatException {
      AppNotification.error(loc.naLibraryFull);
    }
  }

  Future<void> _delete(BuildContext context, String name) async {
    final loc = AppLocalizations.of(context);
    if (await AppDialog.confirm(
          context,
          title: loc.naDeleteTheme(name),
          confirmLabel: loc.ncDelete,
          danger: true,
        ) &&
        context.mounted) {
      draft.updateLibrary(themes: {...draft.library.themes}..remove(name));
    }
  }

  void _load(BuildContext context, String data) {
    try {
      draft.useTheme(data);
      onLoad();
    } on FormatException {
      AppNotification.error(AppLocalizations.of(context).naInvalidTheme);
    }
  }

  Future<void> _export(BuildContext context, String data) async {
    final loc = AppLocalizations.of(context);
    try {
      await Clipboard.setData(
        ClipboardData(
          text: AppearanceConfig.exportTheme(AppearanceConfig.decode(data)),
        ),
      );
      AppNotification.success(loc.naCopied);
    } on FormatException {
      AppNotification.error(loc.naInvalidTheme);
    } on PlatformException {
      AppNotification.error(loc.naClipboardError);
    }
  }

  Future<void> _import(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final data = await AppDialog.input(
      context,
      title: loc.naImport,
      hint: loc.naPaste,
      confirmLabel: loc.naPreview,
      maxLines: 4,
    );
    if (data != null && context.mounted) _load(context, data.trim());
  }

  @override
  Widget build(BuildContext context) {
    final controls = EditorControls(context, draft);
    final loc = controls.loc;
    final themes = draft.library.themes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        controls.group(loc.naLibrary, [
          NChatSettingsRow(
            icon: AppIcons.add01,
            label: loc.naSaveTheme,
            onTap: () => _name(context),
          ),
          NChatSettingsRow(
            icon: AppIcons.download01,
            label: loc.naImport,
            onTap: () => _import(context),
          ),
          NChatSettingsRow(
            icon: AppIcons.copy01,
            label: loc.naExport,
            onTap: () =>
                _export(context, AppearanceConfig.exportTheme(draft.values)),
          ),
        ]),
        Text(loc.naLibraryHint, style: context.appColors.typography.bodySub),
        const SizedBox(height: AppSpacing.sectionGap),
        if (themes.isNotEmpty)
          controls.group(loc.naSavedThemes, [
            for (final e in themes.entries)
              NChatSettingsRow(
                label: e.key,
                icon: AppIcons.paintBoard,
                onTap: () => _load(context, e.value),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) {
                    switch (action) {
                      case 'duplicate':
                        _name(context, source: e.key, duplicate: true);
                      case 'rename':
                        _name(context, source: e.key);
                      case 'export':
                        _export(context, e.value);
                      case 'delete':
                        _delete(context, e.key);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'duplicate',
                      child: Text(loc.naDuplicate),
                    ),
                    PopupMenuItem(value: 'rename', child: Text(loc.naRename)),
                    PopupMenuItem(value: 'export', child: Text(loc.naExport)),
                    PopupMenuItem(value: 'delete', child: Text(loc.ncDelete)),
                  ],
                  icon: const AppIcon(AppIcons.settings02),
                ),
              ),
          ]),
      ],
    );
  }
}
