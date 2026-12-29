import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/features/startup/startup.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:kumaanime/core/ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (defaultTargetPlatform == TargetPlatform.android) {
    await Firebase.initializeApp();
  }
  await Hive.initFlutter();
  final box = await Hive.openBox('nova_device_qa');
  appTheme = AppColors.dark;
  currentUserSettings = SettingsModal.fromMap({});
  int index = 1;
  runApp(NovaOpening(ready: true, background: appTheme.background, child: ChangeNotifierProvider(
    create: (_) => MusicController(storage: box),
    child: MaterialApp(debugShowCheckedModeBanner: false, locale: const Locale('id'),
      theme: AppTheme.build(appTheme), localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      home: StatefulBuilder(builder: (context, update) => Scaffold(
        extendBody: true,
        body: index == 1 ? const MusicPage() : const Center(child: Text('Nova')),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const MusicMiniPlayer(),
          AndroidNavBar(index: index, onSelect: (i) => update(() => index=i), items: const [
            AndroidNavItem(icon: Icons.home_rounded, label:'Nova'),
            AndroidNavItem(icon: Icons.graphic_eq_rounded, label:'Musik'),
          ]),
        ]),
      )),
    ),
  )));
}
