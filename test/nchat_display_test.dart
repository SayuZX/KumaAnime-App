import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/emojiFontService.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/conversation.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/pages/chat_settings_page.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccessibilityPage.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'nova_capture.dart';

class _FontPaths extends PathProviderPlatform {
  _FontPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(themeMode: 'light');
    appTheme = AppColors.light;
  });
  tearDown(() => currentUserSettings = null);

  test('emoji font survives source removal and rejects a failed replacement', () async {
    final root = await Directory.systemTemp.createTemp('nova-font-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FontPaths(root.path);
    Hive.init(root.path);
    final service = EmojiFontService.instance;
    addTearDown(() async {
      PathProviderPlatform.instance = previous;
      await Hive.close();
      await root.delete(recursive: true);
    });
    final data = await rootBundle.load('lib/assets/fonts/NotoSans-Regular.ttf');
    final bytes = Uint8List.sublistView(data);
    final source = await File('${root.path}/source.ttf').writeAsBytes(bytes);
    await service.import(source.path, label: 'Noto');
    await source.delete();
    await Hive.close();
    await service.load();
    final box = Hive.box(HiveBox.kumaanime.boxName);
    final copy = File(box.get('emoji_font_path') as String);
    expect(await copy.readAsBytes(), bytes);
    expect(AppTokens.emojiFallback, [EmojiFontService.familyName]);
    final empty = await File('${root.path}/empty.otf').create();
    await expectLater(service.import(empty.path), throwsFormatException);
    expect(service.displayName.value, 'Noto');
    expect(box.get('emoji_font_path'), copy.path);
    await service.clear();
    expect(AppTokens.emojiFallback, isEmpty);
    expect(await copy.exists(), isFalse);
    expect(box.containsKey('emoji_font_path'), isFalse);
    expect(box.containsKey('emoji_font_name'), isFalse);
  });

  testWidgets('cached TGS follows live behavior settings and reduced motion', (tester) async {
    final dir = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('nova-tgs-');
      await File('${dir.path}/local.tgs').writeAsBytes(gzip.encode(utf8.encode(
        '{"v":"5.7.4","fr":24,"ip":0,"op":24,"w":64,"h":64,"layers":[]}',
      )));
      return dir;
    }))!;
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    final settings = NChatSettings.instance..attach(box, null);
    addTearDown(() async {
      settings.detach();
      await box.close();
      await dir.delete(recursive: true);
    });
    await box.put('sticker_local_cache', {'sample': '${dir.path}/local.tgs'});
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      theme: AppTheme.build(appTheme),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const NChatFontScope(child: Column(children: [
        NChatRemoteSticker(reference: 'tg:sample', size: 64),
        Expanded(child: NChatBehaviorPage()),
      ])),
    ));
    final animation = find.byType(LottieBuilder);
    for (var i = 0; i < 20 && animation.evaluate().isEmpty; i++) {
      await tester.runAsync(() => File('${dir.path}/local.tgs').readAsBytes());
      await tester.pump();
    }
    bool? playing() => tester.widget<LottieBuilder>(animation).animate;
    expect(playing(), isTrue);
    final loc = lookupAppLocalizations(const Locale('en'));
    final toggle = find.text(loc.nsAnimateStickers);
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    expect(playing(), isFalse);
    settings.detach();
    settings.attach(box, null);
    await tester.pump();
    expect(playing(), isFalse);
    await tester.tap(toggle);
    await tester.pump();
    expect(playing(), isTrue);
    final display = NChatPrefsService.instance;
    await display.save(display.prefs.copyWith(reduceChatMotion: true));
    await tester.pump();
    expect(playing(), isFalse);
    expect(settings.flag('animateStickers'), isTrue);
    await display.save(const NChatDisplayPrefs());
    await tester.pump();
    expect(playing(), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('chat display changes preserve drafts and survive closing Hive', (
    tester,
  ) async {
    final service = NChatPrefsService.instance;
    final dir = await tester.runAsync(
      () => Directory.systemTemp.createTemp('nova-display'),
    );
    Hive.init(dir!.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    await tester.runAsync(() async {
      await Hive.openBox(HiveBox.kumaanime.boxName);
      await service.load();
    });
    final input = TextEditingController();
    addTearDown(input.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(appTheme),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: NChatFontScope(
          child: Scaffold(
            body: NChatMessageComposer(
              controller: input,
              hint: 'Message',
              onSend: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Unsent');
    await tester.pump();
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    final before = NChatTokens.bubbleOut;
    await tester.runAsync(() async {
      expect(
        await service.save(
          service.prefs.copyWith(contrast: 1.35, reduceChatMotion: true),
        ),
        isTrue,
      );
    });
    await tester.pump();
    expect(
      MediaQuery.disableAnimationsOf(tester.element(find.byType(TextField))),
      isTrue,
    );
    expect(
      tester.state<EditableTextState>(find.byType(EditableText)),
      same(field),
    );
    expect(input.text, 'Unsent');
    expect(NChatTokens.bubbleOut, isNot(before));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await Hive.close();
      final restored = await Hive.openBox(HiveBox.kumaanime.boxName);
      final settings = NChatDisplayPrefs.fromMap(
        restored.get('nchat_display_prefs') as Map,
      );
      expect(settings.contrast, 1.35);
      expect(settings.reduceChatMotion, isTrue);
      await service.save(const NChatDisplayPrefs());
    });
  });

  testWidgets('performance choices do not undo reduced motion', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    await tester.runAsync(loadNovaFonts);
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    final settings = NChatSettings.instance..attach(box, null);
    addTearDown(() async {
      settings.detach();
      await box.close();
    });
    await NChatPrefsService.instance.save(const NChatDisplayPrefs());
    await settings.update({'disableAnimations': true});
    final app = AppProvider();
    addTearDown(app.dispose);
    const locale = Locale('id');
    final loc = lookupAppLocalizations(locale);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          theme: app.materialTheme,
          locale: locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const NChatPerformanceScope(
            child: NChatFontScope(child: AndroidNChatAccessibilityPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(loc.ahPerformanceAccessibility), findsOneWidget);
    await captureNova(tester, 'nchat-performance-id');
    for (final (label, mode) in [
      (loc.ahLite, 'lite'),
      (loc.nstoreHigh, 'high'),
      (loc.ahBalanced, 'balanced'),
      (loc.nsAuto, 'automatic'),
    ]) {
      final option = find.text(label);
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(settings.text('performanceMode'), mode);
      if (mode != 'automatic') expect(NChatPerformance.tier.value.name, mode);
      expect(settings.flag('disableAnimations'), isTrue);
      expect(find.text(loc.audioFxOff), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'leaving accessibility immediately after adjusting contrast keeps the last value',
    (tester) async {
      final service = NChatPrefsService.instance;
      final box = await Hive.openBox(
        HiveBox.kumaanime.boxName,
        bytes: Uint8List(0),
      );
      addTearDown(box.close);
      await service.save(const NChatDisplayPrefs());
      final app = AppProvider();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            theme: app.materialTheme,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AndroidNChatAccessibilityPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final more = find.byTooltip('+');
      await tester.scrollUntilVisible(
        more,
        280,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpWidget(const SizedBox.shrink());
      final stored = NChatDisplayPrefs.fromMap(
        box.get('nchat_display_prefs') as Map,
      );
      expect(stored.contrast, closeTo(1.05, .001));
      await service.save(const NChatDisplayPrefs());
    },
  );

  testWidgets(
    'a draft survives light, dark, AMOLED and both system brightnesses',
    (tester) async {
      final input = TextEditingController();
      addTearDown(input.dispose);
      for (final (mode, platform, expected) in [
        ('light', Brightness.dark, AppColors.light),
        ('dark', Brightness.light, AppColors.dark),
        ('amoled', Brightness.light, AppColors.amoled),
        ('system', Brightness.dark, AppColors.dark),
        ('system', Brightness.light, AppColors.light),
      ]) {
        currentUserSettings = SettingsModal(themeMode: mode);
        appTheme = ThemePreset.nova.resolve(currentUserSettings, platform);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(appTheme),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: NChatWallpaper.build(
                'none',
                child: Column(
                  children: [
                    const NChatBubble(
                      message: ChatMessage(
                        id: 'm',
                        senderId: 'me',
                        text: 'Hello',
                      ),
                      mine: true,
                      delivery: NChatDelivery.read,
                    ),
                    NChatMessageComposer(
                      controller: input,
                      hint: 'Message',
                      onSend: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (mode == 'light')
          await tester.enterText(find.byType(TextField), 'Unsent');
        expect(find.text('Unsent'), findsOneWidget);
        expect(NChatTokens.wallpaperBase, expected.background);
        for (final (bg, fg) in [
          (NChatTokens.bubbleIn, NChatTokens.onBubbleIn),
          (NChatTokens.bubbleOut, NChatTokens.onBubbleOut),
        ]) {
          final values = [bg.computeLuminance(), fg.computeLuminance()]..sort();
          expect(bg.a, 1);
          expect(
            (values.last + .05) / (values.first + .05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    },
  );
}
