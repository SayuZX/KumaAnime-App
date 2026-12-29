import 'dart:io';

import 'package:kumaanime/ui/android/pages/settings/appIconSection.dart';
import 'package:kumaanime/ui/pages/settingPages/appearance.dart';
import 'package:material_ui/material_ui.dart';

class AndroidAppearancePage extends StatelessWidget {
  const AndroidAppearancePage({super.key});

  @override
  Widget build(BuildContext context) => AppearanceSetting(
    launcherIcons: Platform.isAndroid ? const AppIconSection() : null,
  );
}
