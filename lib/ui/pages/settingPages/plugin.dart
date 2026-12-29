import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/sources.dart';
import 'package:material_ui/material_ui.dart';

class PluginPage extends StatefulWidget {
  const PluginPage({super.key});

  @override
  State<PluginPage> createState() => _PluginPageState();
}

class _PluginPageState extends State<PluginPage> {
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final sources = SourceManager.instance;
    final installed = sources.sources.isEmpty
        ? sources.inbuiltSources
        : sources.sources;
    final selected =
        currentUserSettings?.preferredProvider ??
        installed.firstOrNull?.identifier;
    return SettingsDetail(
      title: l.manageProviders,
      children: [
        FluentOverline(l.defaultProvider),
        SettingsRows(
          indent: AppSpacing.lg,
          children: [
            for (final source in installed)
              AppRadioTile(
                label: source.name,
                description: source.version.isEmpty
                    ? null
                    : '${l.aiRowVersion} ${source.version}',
                selected: selected == source.identifier,
                onTap: () async {
                  if (selected == source.identifier) return;
                  if (!await saveSettings(
                    SettingsModal(preferredProvider: source.identifier),
                  )) return;
                  if (mounted) setState(() {});
                },
              ),
          ],
        ),
      ],
    );
  }
}
