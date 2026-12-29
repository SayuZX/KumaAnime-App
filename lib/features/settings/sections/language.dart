import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class LanguageSettings extends StatelessWidget {
  const LanguageSettings({super.key, required this.embedded});
  final bool embedded;

  static const languages = {'en': 'English', 'id': 'Bahasa Indonesia'};

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final current = context.select<AppProvider, String>(
      (_) => currentUserSettings?.locale ?? l.localeName,
    );
    return SettingsDetail(
      title: l.ctLanguage,
      embedded: embedded,
      children: [
        FluentOverline(l.ctSelectLanguage),
        SettingsRows(
          indent: AppSpacing.lg,
          children: [
            for (final language in languages.entries)
              AppRadioTile(
                label: language.value,
                selected: current == language.key,
                onTap: () async {
                  if (language.key == current) return;
                  final app = context.read<AppProvider>();
                  await Settings().writeSettings(
                    SettingsModal(locale: language.key),
                  );
                  app.justRefresh();
                },
              ),
          ],
        ),
      ],
    );
  }
}
