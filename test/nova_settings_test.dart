import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/models/app_user.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/home/models/folders.dart';
import 'package:kumaanime/features/nchat/home/pages/message_requests_page.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/navigation/about.dart';
import 'package:kumaanime/features/nchat/settings/navigation/history.dart';
import 'package:kumaanime/features/nchat/settings/navigation/router.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/settings/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatFoldersPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidLogsPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidPlaybackPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidSettingsPage.dart';
import 'package:kumaanime/features/app_icons/app_icons.dart';
import 'package:kumaanime/features/app_icons/widgets/app_icon_card.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleText.dart';
import 'package:kumaanime/ui/pages/settingPages/content.dart';
import 'package:kumaanime/ui/pages/settingPages/notifications.dart';
import 'package:kumaanime/ui/pages/settingPages/storage.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitle.dart';
import 'package:kumaanime/ui/pages/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

class _IconAccount extends IconEntitlementService {
  @override
  String get uid => 'subscriber';
  @override
  Stream<String?> get accounts => const Stream.empty();
  @override
  Stream<String> get changes => const Stream.empty();
}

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
            child: AppNotificationHost(child: child!),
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

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _dismiss(WidgetTester tester) async {
  AppNotification.dismiss();
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    currentUserSettings = null;
    userPreferences = null;
    appTheme = AppColors.dark;
  });

  testWidgets('video reset preserves saved subtitle style, language and fullscreen preview', (tester) async {
    await _show(tester, page: const AndroidPlaybackPage(), size: const Size(430, 1200));
    final l = AppLocalizations.of(tester.element(find.byType(AndroidPlaybackPage)));
    await _tap(tester, find.text(l.pbResumePlayback));
    await _tap(tester, find.text(l.pbPreferredQuality));
    await _tap(tester, find.text('1080p'));
    final video = await Settings().getSettings();
    expect(video.resumePlayback, isFalse);
    expect(video.preferredQuality, '1080p');
    await _tap(tester, find.text(l.plrSubtitleSettings));
    await _tap(tester, find.text(l.subEng));
    await _tap(tester, find.text(l.subBold));
    await _tap(tester, find.text(l.subEmbeddedStyles));
    await tester.scrollUntilVisible(find.byType(SubtitleText), -350,
        scrollable: find.byType(Scrollable).first);
    await _tap(tester, find.byTooltip(l.subPreviewMode));
    await _tap(tester, find.text('2'));
    final sample = tester.widget<SubtitleText>(find.byType(SubtitleText));
    expect(sample.text, l.subSample2);
    expect(sample.style.fontWeight, FontWeight.w700);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byTooltip(l.subPreviewMode), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(l.pbResetPlayback), 390, scrollable: find.byType(Scrollable).first);
    await _tap(tester, find.text(l.pbResetPlayback));
    final restored = await Settings().getSettings();
    expect(restored.resumePlayback, isTrue);
    expect(restored.preferredQuality, '720p');
    final subtitle = (await UserPreferences.getUserPreferences()).subtitleSettings!;
    expect(subtitle.defaultLanguage, 'English');
    expect(subtitle.bold, isTrue);
    expect(subtitle.useEmbeddedStyles, isFalse);
  });

  testWidgets('video and subtitle controls roll back on Hive failure and recover after reopening', (tester) async {
    await _show(tester, page: const AndroidPlaybackPage(), size: const Size(430, 1200));
    final l = AppLocalizations.of(tester.element(find.byType(AndroidPlaybackPage)));
    final name = HiveBox.kumaanime.boxName;
    Future<Box<T>> reopen<T>(Box previous) async {
      await previous.close();
      final box = await Hive.openBox<T>(name, bytes: Uint8List(0));
      addTearDown(box.close);
      return box;
    }
    final busy = await reopen<String>(Hive.box(name));
    await _tap(tester, find.text(l.pbResumePlayback));
    expect(currentUserSettings!.resumePlayback, isTrue);
    expect(find.text(l.nchatAccountSaveFailed), findsOneWidget);
    await _dismiss(tester);
    await _tap(tester, find.text(l.plrSubtitleSettings));
    expect(find.byType(SubtitleSettingPage), findsOneWidget);
    expect(find.text(l.novaRefreshFailed), findsOneWidget);
    final ready = await reopen<dynamic>(busy);
    await _tap(tester, find.text(l.retry));
    expect(find.byType(SubtitleText), findsOneWidget);
    final locked = await reopen<String>(ready);
    await _tap(tester, find.text(l.subBold));
    expect(find.text(l.nvpSaveFailed), findsOneWidget);
    await _dismiss(tester);
    await tester.scrollUntilVisible(find.byType(SubtitleText), -350,
        scrollable: find.byType(Scrollable).first);
    expect(tester.widget<SubtitleText>(find.byType(SubtitleText)).style.fontWeight, FontWeight.w500);
    await reopen<dynamic>(locked);
    await _tap(tester, find.text(l.subBold));
    expect((await UserPreferences.getUserPreferences()).subtitleSettings!.bold, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.text(l.pbResumePlayback));
    expect((await Settings().getSettings()).resumePlayback, isFalse);
  });

  testWidgets('folder menu persists a rename and deletes only its own rules after confirmation', (tester) async {
    final prefs = NChatSettings.instance;
    addTearDown(prefs.detach);
    await _show(tester, page: const AndroidChatFoldersPage());
    final l = AppLocalizations.of(tester.element(find.byType(AndroidChatFoldersPage)));
    expect(await prefs.update({
      'folders': [
        const NChatFolder(id: 'work', name: 'Projects').toMap(),
        const NChatFolder(id: 'work2', name: 'Reading').toMap(),
      ],
      'folderTypes': ['work:direct', 'work2:group'],
      'hiddenCategories': ['work', 'work2'],
    }), isTrue);
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Projects'));
    await _tap(tester, find.text(l.ncRename));
    await tester.enterText(find.byType(TextField), '  Office  ');
    await _tap(tester, find.text(l.ncRename));
    expect(find.text('Office'), findsOneWidget);
    expect(find.text(l.ncFolderSaved), findsOneWidget);
    await _dismiss(tester);
    await _tap(tester, find.byTooltip('Office'));
    await _tap(tester, find.text(l.ncDelete));
    await _tap(tester, find.text(l.ncCancel));
    expect(find.text('Office'), findsOneWidget);
    await _tap(tester, find.byTooltip('Office'));
    await _tap(tester, find.text(l.ncDelete));
    await _tap(tester, find.text(l.ncDelete));
    expect(find.text('Office'), findsNothing);
    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('Office · ${l.mlsEntryDeleted}'), findsOneWidget);
    await _dismiss(tester);
    prefs.detach();
    await ChatService.instance.loadPrefs();
    await tester.pumpAndSettle();
    expect(ChatService.instance.folders.single.id, 'work2');
    expect(prefs.list('folderTypes'), ['work2:group']);
    expect(prefs.list('hiddenCategories'), ['work2']);
    await _tap(tester, find.text('Reading'));
    expect(find.text(l.stateOfflineTitle), findsOneWidget);
    await tester.tap(find.text(l.btnRetryGeneric));
    await tester.pumpAndSettle();
    expect(find.text(l.ahSignInAgain), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Reading'), findsOneWidget);
  });

  test('reordering visible pins preserves an archived slot after reloading the inbox cache', () async {
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    addTearDown(box.close);
    final prefs = NChatSettings.instance;
    addTearDown(prefs.detach);
    final chat = ChatService.instance;
    await chat.loadPrefs();
    expect(await prefs.update({
      'pinned': ['first', 'private', 'last'],
      'archived': ['private'],
    }), isTrue);
    final visible = chat.pinned.where((id) => !chat.archived.contains(id)).toList();
    await chat.reorderPinned(reorderVisible(chat.pinned, visible, 1, 0));
    await chat.reorderPinned(['first', 'removed']);
    prefs.detach();
    await chat.loadPrefs();
    expect(chat.pinned.toList(), ['last', 'private', 'first']);
    expect(chat.archived, {'private'});
  });

  testWidgets('requests retry after losing the signed-in account requires authentication, not an empty inbox', (tester) async {
    await _show(tester, page: const MessageRequestsPage(uid: 'former-owner'));
    final l = AppLocalizations.of(tester.element(find.byType(MessageRequestsPage)));
    await _tap(tester, find.text(l.btnRetryGeneric));
    expect(find.text(l.ahSignInAgain), findsOneWidget);
    expect(find.text(l.homeNoRequests), findsNothing);
    expect(find.text(l.btnRetryGeneric), findsOneWidget);
  });

  testWidgets('About and issue reporting open the exact public destinations outside Nova', (tester) async {
    final package = PackageInfo(appName: 'Nova Test', packageName: 'test.nova', version: '2.1', buildNumber: '77');
    await _show(tester, page: NChatAboutPage(package: package), size: const Size(420, 1100));
    final loc = AppLocalizations.of(tester.element(find.byType(NChatAboutPage)));
    final urls = <String>[];
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (call) async {
      final args = call.arguments as Map;
      expect(args['useWebView'], isFalse);
      urls.add(args['url'] as String);
      return true;
    });
    await _tap(tester, find.text(loc.ncWhatsNew));
    await openHubEntry(tester.element(find.byType(NChatAboutPage)), hubCatalog(loc, package).entries['issues']!);
    await tester.pumpAndSettle();
    expect(urls, ['https://github.com/SayuZX/KumaAnime-App/releases', 'https://github.com/SayuZX/KumaAnime-App/issues']);
    expect(find.text(loc.ncLinkInvalid), findsNothing);
  });

  testWidgets('About reveals persisted developer tools only after seven taps and opens message logs', (tester) async {
    final package = PackageInfo(appName: 'Nova Test', packageName: 'test.nova', version: '2.1', buildNumber: '77');
    await _show(tester, page: NChatAboutPage(package: package), size: const Size(420, 1100));
    final l = AppLocalizations.of(tester.element(find.byType(NChatAboutPage)));
    expect(find.text('${l.ncAppVersion} 2.1 (77)'), findsOneWidget);
    await _tap(tester, find.text(l.ncCommunityGuidelines));
    expect(find.byType(NovaPolicyReader), findsOneWidget);
    expect(find.text('Respect boundaries'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    String? link;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
        link = (call.arguments as Map)['url'];
        throw MissingPluginException();
      },
    );
    await _tap(tester, find.text(l.ncWhatsNew));
    expect(Uri.parse(link!).path, '/SayuZX/KumaAnime-App/releases');
    expect(find.text(l.ncLinkInvalid), findsOneWidget);
    await _dismiss(tester);
    final issues = hubCatalog(l, package).entries['issues']!;
    await openHubEntry(tester.element(find.byType(NChatAboutPage)), issues);
    await tester.pumpAndSettle();
    expect(Uri.parse(link!).path, '/SayuZX/KumaAnime-App/issues');
    expect(find.text(l.ncLinkInvalid), findsOneWidget);
    expect(const SettingsHistory(null).read(), ['issues']);
    await _dismiss(tester);
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text('Nova Test'));
      await tester.pump(const Duration(milliseconds: 55));
    }
    expect(find.text(l.ncLogs), findsNothing);
    await _tap(tester, find.text('Nova Test'));
    await NChatPrefsService.instance.load();
    expect(NChatPrefsService.instance.prefs.developerMode, isTrue);
    expect(find.text('test.nova'), findsOneWidget);
    await _dismiss(tester);
    await _tap(tester, find.text(l.ncLogs));
    Logs.messages.log('visible test entry', addToBuffer: true);
    addTearDown(Logs.messages.clearLog);
    await tester.pumpAndSettle();
    expect(find.text('[MESSAGES]: visible test entry'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.text('Nova Test'));
      await tester.pump(const Duration(milliseconds: 55));
    }
    await tester.pumpAndSettle();
    await NChatPrefsService.instance.load();
    expect(NChatPrefsService.instance.prefs.developerMode, isFalse);
    expect(find.text(l.ncLogs), findsNothing);
  });

  testWidgets('log export retries a filesystem denial, replaces snapshots and clears only the selected buffer', (tester) async {
    final dir = Directory.systemTemp.createTempSync('nova-log-export-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final downloads = File('${dir.path}/downloads')..createSync();
    await _show(tester, page: const AndroidLogsPage(initialTab: 1), prefs: {'downloadPath': downloads.path});
    final l = AppLocalizations.of(tester.element(find.byType(AndroidLogsPage)));
    Logs.messages.log('first', addToBuffer: true);
    Logs.messages.log('second', addToBuffer: true);
    Logs.player.log('video', addToBuffer: true);
    addTearDown(Logs.messages.clearLog);
    addTearDown(Logs.player.clearLog);
    await tester.pumpAndSettle();
    Future<void> save() async {
      final button = tester.widget<AppIconButton>(find.byWidgetPredicate(
        (w) => w is AppIconButton && w.tooltip == l.logSaveTooltip,
      ));
      await tester.runAsync(button.onPressed! as Future<void> Function());
      await tester.pumpAndSettle();
    }
    await save();
    expect(find.text(l.nsLogSaveFailed), findsOneWidget);
    await _dismiss(tester);
    downloads.deleteSync();
    await save();
    expect(find.text(l.logSavedToDownloads), findsOneWidget);
    await _dismiss(tester);
    await save();
    final path = '${downloads.path}/logs/${Logs.app.session}';
    expect(File('$path/MESSAGES.txt').readAsStringSync(), '[MESSAGES]: first\n[MESSAGES]: second');
    expect(File('$path/PLAYER.txt').readAsStringSync(), '[PLAYER]: video');
    await _dismiss(tester);
    await tester.enterText(find.byType(TextField), 'SECOND');
    await tester.pumpAndSettle();
    String? copied;
    var denied = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        if (denied) throw PlatformException(code: 'denied');
        copied = (call.arguments as Map)['text'];
      }
      return null;
    });
    await _tap(tester, find.byTooltip(l.logCopyTooltip));
    expect(copied, isNull);
    expect(find.text(l.nsLogCopyFailed), findsOneWidget);
    await _dismiss(tester);
    denied = false;
    await _tap(tester, find.byTooltip(l.logCopyTooltip));
    expect(copied, '[MESSAGES]: second');
    expect(find.text(l.logCopied), findsOneWidget);
    await _dismiss(tester);
    await _tap(tester, find.byTooltip(l.logClearTooltip));
    expect(find.text(l.logNoLogsYet), findsOneWidget);
    expect(Logs.player.logNotifier.value, ['[PLAYER]: video']);
    Logs.messages.log('second after clear', addToBuffer: true);
    await tester.pumpAndSettle();
    expect(Logs.messages.logNotifier.value, ['[MESSAGES]: second after clear']);
  });

  testWidgets('launcher retries an absent native switcher and rejects an unknown selection', (tester) async {
    const channel = MethodChannel('kumaanime.app/launcher_icon');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel, (call) async => throw MissingPluginException(),
    );
    final controller = AppIconController(service: AppIconService(entitlements: _IconAccount()));
    addTearDown(controller.dispose);
    await _show(tester, page: AppIconSettingsPage(controller: controller));
    final l = AppLocalizations.of(tester.element(find.byType(AppIconSettingsPage)));
    expect(find.text(l.appIconNativeRequired), findsOneWidget);
    var applied = 'unknown';
    var attempts = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getSelection') return applied;
      if (call.method == 'getAccess') return {'active': true};
      expect(call.method, 'applyIcon');
      expect(call.arguments, {'id': 'default', 'uid': 'subscriber'});
      attempts++;
      if (attempts == 2) return 'default'; // OEM acknowledged but did not retain it.
      if (attempts == 3) applied = 'default';
      return applied;
    });
    await _tap(tester, find.text(l.retry));
    expect(find.text(l.appIconLoadFailed), findsOneWidget);
    applied = 'nova_premium_jade';
    await _tap(tester, find.text(l.retry));
    String selected() => tester.widgetList<AppIconCard>(find.byType(AppIconCard))
        .singleWhere((card) => card.applied).icon.id;
    expect(selected(), applied);
    for (var attempt = 0; attempt < 2; attempt++) {
      await _tap(tester, find.byKey(const ValueKey('restore-icon')));
      expect(find.text(l.appIconApplyFailed), findsOneWidget);
      expect(find.textContaining(l.appIconChanged), findsNothing);
      expect(selected(), 'nova_premium_jade');
      await _dismiss(tester);
    }
    await _tap(tester, find.byKey(const ValueKey('restore-icon')));
    expect(find.textContaining(l.appIconChanged), findsOneWidget);
    expect(selected(), 'default');
    await _dismiss(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    applied = 'nova_premium_jade';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(selected(), applied);
    expect(attempts, 3);
    await tester.pumpWidget(const SizedBox());
    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
  });

  testWidgets('support connection fails locally and allows another attempt without entering a room', (tester) async {
    var attempts = 0;
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.firebase_core_platform_interface.FirebaseCoreHostApi.initializeCore',
      (message) async {
        attempts++;
        return null;
      },
    );
    await _show(tester, page: const AndroidSupportPage());
    final l = AppLocalizations.of(tester.element(find.byType(AndroidSupportPage)));
    await _tap(tester, find.text(l.supportChatOpen));
    expect(find.text(l.supportChatUnavailable), findsOneWidget);
    await _tap(tester, find.text(l.watchQuotaRetry));
    expect(attempts, 2);
    expect(find.text(l.supportChatUnavailable), findsOneWidget);
    expect(find.textContaining('firebase_unavailable'), findsNothing);
    expect(find.text(l.watchQuotaRetry), findsOneWidget);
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
      expect(find.text(const PolicyText(false).center), findsOneWidget);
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
    'local alerts preserve download preferences and expose the real update center',
    (tester) async {
      await _show(
        tester,
        page: const NotificationSetting(),
        prefs: {'useQueuedDownloads': true},
      );
      expect(find.text('Update Center'), findsOneWidget);
      await tester.tap(find.text('Download complete'));
      await tester.pumpAndSettle();
      final saved = await Settings().getSettings();
      expect(saved.notifyDownloadComplete, isFalse);
      await tester.tap(find.text('Reset notifications'));
      await tester.pumpAndSettle();
      final restored = await Settings().getSettings();
      expect(restored.notifyDownloadComplete, isTrue);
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
