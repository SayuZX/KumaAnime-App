import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' show LiveWidgetController, find;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart' show AppTheme;
import 'package:kumaanime/features/app_icons/app_icons.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode ||
      !Platform.isAndroid ||
      novaApiBaseUrl != 'https://nova.invalid' ||
      (await PackageInfo.fromPlatform()).packageName !=
          'app.kumaanime.iconqa') {
    throw StateError('Use iconqa.init.gradle and the demo project');
  }
  final app = await Firebase.initializeApp();
  if (app.options.projectId != 'demo-nova-nchat')
    throw StateError('Not the demo project');
  final auth = FirebaseAuth.instance;
  await auth.useAuthEmulator('127.0.0.1', 39199, automaticHostMapping: false);
  currentUserSettings = SettingsModal(
    darkMode: true,
    locale: 'en',
    cardScale: 1,
  );
  userPreferences = UserPreferencesModal.defaults();
  final controller = AppIconController.instance;
  const launcher = LauncherIconService();
  final tester = LiveWidgetController(binding);
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) => AppNotificationHost(child: child!),
      home: const AppIconSettingsPage(),
    ),
  );
  final bridge = await Socket.connect(InternetAddress.loopbackIPv4, 38763);
  Future<void> settle() async {
    for (var attempt = 0; attempt < 160; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (!controller.loading && !controller.applying) return;
    }
    throw TimeoutException('Icon operation timed out');
  }

  Future<void> tap(String key) async {
    final choice = find.byKey(ValueKey(key));
    await tester.ensureVisible(choice);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(choice);
    await tester.pump(const Duration(milliseconds: 400));
  }

  await settle();
  bridge.writeln(
    jsonEncode({'ready': true, 'selection': await launcher.selection()}),
  );
  await for (final line
      in bridge
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    final data = jsonDecode(line) as Map<String, dynamic>;
    final id = data['id'] as String?;
    switch (data['action']) {
      case 'login':
        await auth.signInWithEmailAndPassword(
          email: data['email'],
          password: data['password'],
        );
      case 'logout':
        await auth.signOut();
      case 'refresh':
        await controller.refresh();
      case 'tap':
        await tap('app-icon-$id');
        await tap('apply-icon');
      case 'restore':
        await tap('restore-icon');
      case 'deny':
        try {
          await launcher.apply(id!, auth.currentUser?.uid);
          throw StateError('Native launcher accepted an unpaid account');
        } on PlatformException catch (e) {
          if (e.code != 'subscription_required') rethrow;
        }
      case 'read':
        break;
      default:
        throw StateError('Unknown operation');
    }
    await settle();
    if (data['action'] == 'login' || data['action'] == 'logout') {
      await controller.refresh();
      await settle();
    }
    bridge.writeln(
      jsonEncode({
        'uid': auth.currentUser?.uid,
        'current': controller.currentId,
        'selection': await launcher.selection(),
        'premium': controller.active,
        'error': controller.errorCode,
      }),
    );
  }
}
