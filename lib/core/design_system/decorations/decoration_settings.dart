import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

class NovaDecorationSettings extends StatelessWidget {
  const NovaDecorationSettings({super.key, required this.draft});
  final AppearanceDraft draft;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final store = NChatSettings.instance;
    final choices = {false: loc.nsAuto, true: loc.nciOff};
    return ListenableBuilder(
      listenable: Listenable.merge([draft, store]),
      builder: (context, _) {
        final blocked =
            store.flag('disableDecorations') || store.flag('dataSaver');
        Widget option(String key, String label) {
          final disabled = draft.get<bool>(key);
          return NChatSettingsRow(
            label: label,
            value: blocked ? loc.nsDataLimit : choices[disabled],
            onTap: blocked
                ? null
                : () async {
                    final selection = await AppBottomSheet.choose<bool>(
                      context,
                      title: label,
                      choices: choices,
                      selected: disabled,
                    );
                    if (context.mounted &&
                        selection != null &&
                        selection != disabled &&
                        draft.ownerMatches) {
                      draft.change(key, selection);
                    }
                  },
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            option('disableSeasonal', loc.nsSeasonal),
            option('disableNova2027', loc.nsNova2027),
          ],
        );
      },
    );
  }
}
