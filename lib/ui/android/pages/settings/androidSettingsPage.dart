import 'package:kumaanime/features/settings/settings.dart';
import 'package:material_ui/material_ui.dart';

class AndroidSettingsPage extends StatelessWidget {
  const AndroidSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => const SettingsBrowser(android: true);
}
