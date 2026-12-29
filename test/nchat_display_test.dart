import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/conversation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccessibilityPage.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(themeMode: 'light');
    appTheme = AppColors.light;
  });
  tearDown(() => currentUserSettings = null);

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
