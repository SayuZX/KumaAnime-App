import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.isTab = false, this.onExit});

  final bool isTab;
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.appColors.background,
    body: SettingsBrowser(
      toolbar: FluentAppBar(
        title: AppLocalizations.of(context).settingsTitle,
        showBack: !isTab || onExit != null,
        onBack: onExit,
      ),
    ),
  );
}
