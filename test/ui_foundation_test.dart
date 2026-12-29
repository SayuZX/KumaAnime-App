import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/theme.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/androidAppearancePage.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/pages/settingPages/appearance.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05;
  final y = b.computeLuminance() + .05;
  return math.max(x, y) / math.min(x, y);
}

Widget _host(AppProvider provider, Widget child, {double scale = 1}) =>
    ChangeNotifierProvider.value(
      value: provider,
      child: Consumer<AppProvider>(
        child: child,
        builder: (context, app, page) => MaterialApp(
          theme: app.materialTheme,
          themeAnimationDuration: Duration.zero,
          locale: const Locale('id'),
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
          home: page,
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    currentUserSettings = null;
    appTheme = AppColors.dark;
  });

  test('text and accent are readable on opaque surfaces for every preset and an extreme override', () {
    for (final mode in [
      AppThemeMode.light,
      AppThemeMode.dark,
      AppThemeMode.amoled,
    ]) {
      for (final preset in ThemePreset.values) {
        for (final accent in [null, 0x00ffffff, 0xff000000]) {
          final colors = preset.resolve(
            SettingsModal(themeMode: mode.name, accentColorValue: accent),
            Brightness.light,
          );
          expect(
            _contrast(colors.accent, colors.onAccent),
            greaterThanOrEqualTo(4.5),
          );
          for (final surface in [
            colors.background,
            colors.layer,
            colors.layerAlt,
            colors.sheet,
            colors.accentSoft,
            colors.interactive,
          ]) {
            expect(surface.a, 1);
            for (final ink in [
              colors.text,
              colors.textSub,
              colors.muted,
              colors.accent,
            ]) {
              expect(
                _contrast(surface, ink),
                greaterThanOrEqualTo(4.5),
                reason: '$mode $preset: $ink on $surface',
              );
            }
          }
        }
      }
    }
  });

  test('legacy preferences and dynamic color never substitute the accent for the canvas', () {
    final old = SettingsModal.fromMap({
      'darkMode': true,
      'amoledBackground': true,
    });
    expect(AppThemeMode.fromSettings(old), AppThemeMode.amoled);
    expect(
      ThemePreset.nova.resolve(old, Brightness.light).background,
      Colors.black,
    );
    final light = SettingsModal.fromMap({
      'darkMode': false,
      'materialTheme': true,
    });
    expect(
      ThemePreset.nova.resolve(light, Brightness.dark).background,
      AppColors.light.background,
    );
    final system = SettingsModal.fromMap({
      'themeMode': 'system',
      'darkMode': false,
      'amoledBackground': true,
      'materialTheme': true,
    });
    final dynamicDark = ColorScheme.fromSeed(
      seedColor: Colors.orange,
      brightness: Brightness.dark,
    );
    final night = ThemePreset.nova.resolve(
      system,
      Brightness.dark,
      dynamicDark: dynamicDark,
    );
    expect(night.background, Colors.black);
    expect(night.accent, isNot(AppColors.novaDark));
    expect(
      ThemePreset.nova.resolve(system, Brightness.light).background,
      AppColors.light.background,
    );
    expect(AppColors.dark.background, isNot(Colors.black));
    expect(AppColors.dark.lerp(AppColors.light, .5).layer.a, 1);
  });

  test(
    'Hive restart, concurrent edits and reset preserve unrelated settings',
    () async {
      final temp = await Directory.systemTemp.createTemp('nova-appearance-');
      Hive.init(temp.path);
      addTearDown(() async {
        await Hive.close();
        await temp.delete(recursive: true);
      });
      final settings = Settings();
      final storage = await Hive.openBox(HiveBox.kumaanime.boxName);
      await storage.put(HiveKey.theme.name, 999);
      await storage.put(HiveKey.settings.name, {
        'darkMode': false,
        'locale': 'id',
        'extra': 12,
      });
      currentUserSettings = await settings.getSettings();
      final app = AppProvider(preset: await getTheme());
      addTearDown(app.dispose);
      expect(app.mode, AppThemeMode.light);
      expect(app.preset, ThemePreset.nova);
      await app.applyAccentColor(0xffeecc77);
      await app.applyAccentTheme('purple');
      expect(currentUserSettings!.accentColorValue, isNull);
      await app.applyTheme(ThemePreset.sakura);
      expect(currentUserSettings!.accentTheme, isNull);
      for (final mode in AppThemeMode.values) {
        await Future.wait([
          app.applyThemeMode(mode),
          settings.writeSettings(SettingsModal(textScale: 1.3)),
        ]);
        await Hive.close();
        currentUserSettings = await settings.getSettings();
        final restored = AppProvider(preset: await getTheme());
        expect(restored.mode, mode);
        expect(restored.preset, ThemePreset.sakura);
        expect(currentUserSettings!.textScale, 1.3);
        expect(
          currentUserSettings!.amoledBackground,
          mode == AppThemeMode.amoled,
        );
        expect(
          restored.materialTheme.scaffoldBackgroundColor == Colors.black,
          mode == AppThemeMode.amoled,
        );
        restored.dispose();
      }
      await app.resetAppearance();
      expect(app.mode, AppThemeMode.dark);
      expect(await getTheme(), ThemePreset.nova);
      expect(currentUserSettings!.locale, 'id');
      expect(
        Hive.box(HiveBox.kumaanime.boxName).get(HiveKey.settings.name)['extra'],
        12,
      );
      expect(
        app.materialTheme.scaffoldBackgroundColor,
        AppColors.dark.background,
      );
    },
  );

  testWidgets(
    'Android and desktop share the selected mode; only System tracks platform changes',
    (tester) async {
      final box = await Hive.openBox(
        HiveBox.kumaanime.boxName,
        bytes: Uint8List(0),
      );
      addTearDown(box.close);
      final platform = tester.platformDispatcher;
      platform.platformBrightnessTestValue = Brightness.light;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      await box.put(HiveKey.settings.name, {
        'themeMode': 'system',
        'darkMode': true,
        'reduceMotion': true,
      });
      currentUserSettings = await Settings().getSettings();
      final app = AppProvider();
      addTearDown(app.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(_host(app, const AndroidAppearancePage()));
      await tester.pumpAndSettle();
      AppColors displayed() =>
          tester.element(find.byType(AppThemePicker)).appColors;
      expect(displayed().background, AppColors.light.background);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(displayed().background, AppColors.dark.background);
      expect((await Settings().getSettings()).themeMode, 'system');
      await tester.tap(find.text('AMOLED'));
      await tester.pumpAndSettle();
      expect(displayed().background, Colors.black);
      platform.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(displayed().background, Colors.black);
      await tester.pumpWidget(_host(app, const AppearanceSetting()));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppThemePicker>(find.byType(AppThemePicker)).selected,
        AppThemeMode.amoled,
      );
      await tester.tap(find.text('Gelap'));
      await tester.pumpAndSettle();
      expect(displayed().background, AppColors.dark.background);
      expect((await Settings().getSettings()).amoledBackground, isFalse);
      await tester.tap(find.text('Terang'));
      await tester.pumpAndSettle();
      expect(displayed().background, AppColors.light.background);
      await tester.tap(find.text('Sistem'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AMOLED hitam pekat'));
      await tester.pumpAndSettle();
      expect(displayed().background, AppColors.light.background);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(displayed().background, Colors.black);
      expect((await Settings().getSettings()).themeMode, 'system');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'dropdown uses the chosen typeface and returns the selected item',
    (tester) async {
      String? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.dark, fontFamily: 'Rubik'),
          home: Scaffold(
            body: AppDropdown<String>(
              label: 'Tipe',
              value: 'TV',
              options: const ['TV', 'OVA'],
              labelOf: (value) => value,
              onChanged: (next) => chosen = next,
            ),
          ),
        ),
      );
      final selected = find.text('TV');
      expect(
        DefaultTextStyle.of(tester.element(selected)).style.fontFamily,
        'Rubik',
      );
      await tester.tap(selected);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OVA').last);
      await tester.pumpAndSettle();
      expect(chosen, 'OVA');
    },
  );

  testWidgets('dragging only commits the slider value on release', (
    tester,
  ) async {
    final commits = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.dark),
        home: Scaffold(
          body: AppSliderCard(
            title: 'Teks',
            value: 1,
            min: .8,
            max: 1.4,
            formatValue: (value) => '${(value * 100).round()}%',
            onChanged: commits.add,
            onReset: () => commits.add(1),
            resetLabel: 'Reset',
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final drag = await tester.startGesture(tester.getCenter(slider));
    await drag.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(commits, isEmpty);
    expect(find.text('100%'), findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(commits.single, greaterThan(1));
  });

  testWidgets(
    'themed sheet returns the selection and closes at 200% text scale',
    (tester) async {
      String? selected;
      final app = AppProvider();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        _host(
          app,
          Scaffold(
            body: Builder(
              builder: (context) => AppButton.primary(
                label: 'Bahasa',
                onPressed: () async {
                  selected = await AppBottomSheet.choose<String>(
                    context,
                    title: 'Bahasa',
                    selected: 'en',
                    choices: const {'en': 'English', 'id': 'Indonesia'},
                  );
                },
              ),
            ),
          ),
          scale: 2,
        ),
      );
      await tester.tap(find.text('Bahasa'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Indonesia'));
      await tester.pumpAndSettle();
      expect(selected, 'id');
      expect(find.byType(AppSheetOption), findsNothing);
    },
  );

  testWidgets(
    'large inherited icons cannot widen rows; glyphs scale down independently of hit areas',
    (tester) async {
      final provider = AppProvider();
      addTearDown(provider.dispose);
      var taps = 0;
      const glyph = Key('glyph');
      const small = Key('compact-slot');
      await tester.pumpWidget(
        _host(
          provider,
          Scaffold(
            body: Center(
              child: IconTheme(
                data: const IconThemeData(size: 96),
                child: SizedBox(
                  width: 150,
                  child: Row(
                    children: [
                      const AppIcon(AppIcons.home01, key: glyph),
                      const SizedBox.square(
                        dimension: 12,
                        child: AppIcon(AppIcons.search01, key: small),
                      ),
                      const Expanded(
                        child: Text(
                          'Nova',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      AppIconButton(
                        icon: AppIcons.search01,
                        tooltip: 'Cari',
                        onPressed: () => taps++,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(glyph)), const Size.square(20));
      expect(tester.getSize(find.byKey(small)), const Size.square(12));
      final target = tester.getRect(find.byTooltip('Cari'));
      expect(target.width, greaterThanOrEqualTo(48));
      expect(target.height, greaterThanOrEqualTo(48));
      await tester.tapAt(target.centerLeft + const Offset(3, 0));
      await tester.pumpAndSettle();
      expect(taps, 1);
    },
  );

  testWidgets(
    'static and interactive cards flatten tint and update without replacing the route',
    (tester) async {
      const surface = Key('surface');
      const card = Key('card');
      final child = Scaffold(
        body: Column(
          children: [
            const AppSurface(
              key: surface,
              color: Colors.transparent,
              child: Text('Surface'),
            ),
            AppCard(
              key: card,
              color: const Color(0x45ff0000),
              onTap: () {},
              child: const Text('Card'),
            ),
          ],
        ),
      );
      for (final colors in [
        AppColors.light,
        AppColors.dark,
        AppColors.amoled,
      ]) {
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.build(colors), home: child),
        );
        await tester.pumpAndSettle();
        final box = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byKey(surface),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        expect((box.decoration as BoxDecoration).color, colors.layer);
        final material = tester.widget<Material>(
          find
              .descendant(of: find.byKey(card), matching: find.byType(Material))
              .first,
        );
        expect(
          material.color,
          Color.alphaBlend(const Color(0x45ff0000), colors.layer),
        );
        expect(material.color!.a, 1);
      }
    },
  );

  testWidgets(
    'search clears pending callbacks and a busy button is not actionable',
    (tester) async {
      final queries = <String>[];
      var taps = 0;
      final app = AppProvider();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        _host(
          app,
          Scaffold(
            body: Column(
              children: [
                AppSearchField(hint: 'Cari', onChanged: queries.add),
                AppButton.primary(
                  label: 'Simpan',
                  loading: true,
                  onPressed: () => taps++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'nova');
      await tester.pump();
      await tester.tap(find.byType(AppIconButton));
      await tester.tap(find.text('Simpan'));
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      expect(queries, ['']);
      expect(taps, 0);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );
}
