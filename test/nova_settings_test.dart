import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/models/app_user.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/androidSettingsPage.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/pages/settingPages/content.dart';
import 'package:kumaanime/ui/pages/settingPages/notifications.dart';
import 'package:kumaanime/ui/pages/settingPages/storage.dart';
import 'package:kumaanime/ui/pages/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _Sessions extends Fake implements AuthRepository {
  final _events = StreamController<AppUser?>.broadcast(sync: true);
  @override
  AppUser? session;
  @override
  Stream<AppUser?> get sessions => _events.stream;
  @override
  Stream<AppUser?> watchProfile(String uid) => const Stream.empty();

  void publish({required bool guest}) {
    session = AppUser(
      uid: guest ? 'visitor' : 'member',
      anonymous: guest,
      nickname: guest ? 'Visitor' : 'Alya',
      username: guest ? '' : 'alya',
      role: guest ? UserRole.guest : UserRole.member,
      badges: const [],
      permissions: const [],
      createdAt: DateTime(2025),
      updatedAt: DateTime(2025),
    );
    _events.add(session);
  }
}

Future<void> _show(
  WidgetTester tester, {
  Widget page = const Scaffold(body: AndroidSettingsPage()),
  String language = 'en',
  double scale = 1,
  Size size = const Size(375, 812),
  AuthProvider? auth,
  Map<String, Object> prefs = const {},
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final box = await Hive.openBox(
    HiveBox.kumaanime.boxName,
    bytes: Uint8List(0),
  );
  addTearDown(box.close);
  await box.put(HiveKey.settings.name, {
    'locale': language,
    'reduceMotion': true,
    ...prefs,
  });
  currentUserSettings = await Settings().getSettings();
  final app = AppProvider();
  addTearDown(app.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        if (auth != null) ChangeNotifierProvider.value(value: auth),
      ],
      child: Consumer<AppProvider>(
        child: page,
        builder: (context, app, home) => MaterialApp(
          theme: app.materialTheme,
          themeAnimationDuration: Duration.zero,
          locale: Locale(currentUserSettings!.locale!),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(scale),
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    currentUserSettings = null;
    appTheme = AppColors.dark;
  });

  testWidgets(
    'search reveals folded preferences in either language and restores the fold',
    (tester) async {
      await _show(
        tester,
        language: 'id',
        scale: 1.6,
        size: const Size(320, 700),
        prefs: {'themeMode': 'amoled'},
      );
      await tester.tap(find.text('Preferensi'));
      await tester.pumpAndSettle();
      expect(find.text('Aksesibilitas'), findsNothing);
      await _search(tester, '  REDUCE    motion  ');
      expect(find.text('Aksesibilitas'), findsOneWidget);
      expect(find.text('Kurangi animasi'), findsOneWidget);
      await tester.tap(find.text('Aksesibilitas'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Kurangi animasi'));
      await tester.tap(find.text('Kurangi animasi'));
      await tester.pumpAndSettle();
      expect((await Settings().getSettings()).reduceMotion, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Kurangi animasi'), findsOneWidget);
      await _search(tester, 'zzz-missing');
      expect(find.text('Tidak ada pengaturan yang cocok'), findsOneWidget);
      await _search(tester, '');
      expect(find.text('Aksesibilitas'), findsNothing);
      await tester.tap(find.text('Preferensi'));
      await tester.pumpAndSettle();
      expect(find.text('Aksesibilitas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account and billing results follow restore, login, remote access and logout',
    (tester) async {
      final repo = _Sessions();
      final auth = AuthProvider(repo);
      final access = SubscriptionAccess.instance.state;
      final original = access.value;
      access.value = SubscriptionAccessState.hidden;
      addTearDown(() async {
        access.value = original;
        auth.dispose();
        await repo._events.close();
      });
      await _show(tester, auth: auth);
      expect(find.text('Log In'), findsNothing);
      final initialized = auth.initialize();
      repo.publish(guest: true);
      await initialized;
      await tester.pumpAndSettle();
      expect(find.text('Log In'), findsOneWidget);
      await _search(tester, 'read receipts');
      expect(find.text('No settings match your search'), findsOneWidget);
      repo.publish(guest: false);
      await tester.pumpAndSettle();
      expect(find.text('Privacy & Security'), findsOneWidget);
      await _search(tester, '');
      expect(find.text('Alya'), findsOneWidget);
      expect(find.text('@alya'), findsOneWidget);
      await _search(tester, 'subscription');
      expect(find.text('Subscription'), findsNothing);
      access.value = const SubscriptionAccessState(
        visible: true,
        tester: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Subscription'), findsOneWidget);
      repo.publish(guest: true);
      await tester.pumpAndSettle();
      expect(find.text('Subscription'), findsNothing);
      await _search(tester, '');
      expect(find.text('Alya'), findsNothing);
      expect(find.text('Log In'), findsOneWidget);
    },
  );

  testWidgets(
    'desktop changes language in place and preserves the selected pane',
    (tester) async {
      await _show(
        tester,
        page: const SettingsPage(),
        size: const Size(1120, 760),
      );
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(find.byType(LanguageSettings), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(LanguageSettings),
          matching: find.text('Bahasa Indonesia'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pilih Bahasa'), findsOneWidget);
      expect(find.text('Pengaturan'), findsOneWidget);
      expect((await Settings().getSettings()).locale, 'id');
      await _search(tester, 'Buffer size');
      expect(find.text('Ukuran buffer'), findsOneWidget);
      expect(find.text('Pilih Bahasa'), findsOneWidget);
    },
  );

  testWidgets(
    'cancelling age verification and resetting content never change the language',
    (tester) async {
      await _show(
        tester,
        page: const ContentSetting(),
        language: 'id',
        size: const Size(430, 1100),
        prefs: {
          'blockedGenres': ['Drama'],
        },
      );
      await tester.ensureVisible(find.text('Tampilkan konten dewasa'));
      await tester.tap(find.text('Tampilkan konten dewasa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect((await Settings().getSettings()).showAdultContent, isFalse);
      await tester.ensureVisible(find.text('Atur ulang konten'));
      await tester.tap(find.text('Atur ulang konten'));
      await tester.pumpAndSettle();
      final settings = await Settings().getSettings();
      expect(settings.blockedGenres, isEmpty);
      expect(settings.locale, 'id');
    },
  );

  testWidgets(
    'notification rows persist and reset only the alert preferences',
    (tester) async {
      await _show(
        tester,
        page: const NotificationSetting(),
        prefs: {'useQueuedDownloads': true},
      );
      await tester.tap(find.text('New episode alerts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Background update check'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      final saved = await Settings().getSettings();
      expect(saved.notifyNewEpisode, isTrue);
      expect(saved.updateCheckFrequency, 'weekly');
      await tester.tap(find.text('Reset notifications'));
      await tester.pumpAndSettle();
      final restored = await Settings().getSettings();
      expect(restored.notifyNewEpisode, isFalse);
      expect(restored.updateCheckFrequency, 'off');
      expect(restored.useQueuedDownloads, isTrue);
    },
  );

  testWidgets(
    'reset restores the live cache limit without dropping download preferences',
    (tester) async {
      final cache = PaintingBinding.instance.imageCache;
      final previous = cache.maximumSizeBytes;
      addTearDown(() => cache.maximumSizeBytes = previous);
      await _show(
        tester,
        page: const StorageSetting(),
        size: const Size(400, 1200),
        prefs: {
          'maxCacheSizeMb': 128,
          'autoClearCacheOnExit': true,
          'useQueuedDownloads': true,
        },
      );
      SettingsCachePolicy.applyLimit();
      expect(cache.maximumSizeBytes, 128 * 1024 * 1024);
      await tester.ensureVisible(find.text('Reset storage'));
      await tester.tap(find.text('Reset storage'));
      await tester.pumpAndSettle();
      final saved = await Settings().getSettings();
      expect(saved.autoClearCacheOnExit, isFalse);
      expect(saved.useQueuedDownloads, isTrue);
      expect(cache.maximumSizeBytes, saved.maxCacheSizeMb! * 1024 * 1024);
      expect(saved.maxCacheSizeMb, isNot(128));
    },
  );
}
