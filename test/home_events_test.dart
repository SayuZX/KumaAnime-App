import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_config.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_page.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(SeasonalCalendar.load);
  setUpAll(Nova2027Decoration.loadWindow);
  final settings = NChatSettings.instance;
  late Box box;
  setUp(() async {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    final visibility = VisibilityDetectorController.instance;
    final previous = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = previous);
    box = await Hive.openBox('events', bytes: Uint8List(0));
    settings.attach(box, null);
    currentUserSettings = SettingsModal(darkMode: true);
    appTheme = AppColors.dark;
  });
  tearDown(() async {
    settings.detach();
    await box.close();
    currentUserSettings = null;
  });

  test('seasonal draft survives disk restart but never exports with a shared theme', () async {
    final dir = await Directory.systemTemp.createTemp('home-events');
    addTearDown(() async {
      settings.detach();
      await box.close();
      await dir.delete(recursive: true);
    });
    Future<void> reopen() async {
      settings.detach();
      await box.close();
      box = await Hive.openBox('events', path: dir.path);
      settings.attach(box, null);
    }

    await reopen();
    final draft = AppearanceDraft(
      null,
    )..edit({'mode': 'dark', 'disableSeasonal': true, 'disableNova2027': true});
    expect(await draft.save(), isTrue);
    expect(
      AppearanceConfig.exportTheme(draft.values),
      isNot(contains('disableSeasonal')),
    );
    expect(
      AppearanceConfig.exportTheme(draft.values),
      isNot(contains('disableNova2027')),
    );
    draft.dispose();
    await reopen();
    expect(settings.flag('disableSeasonal'), isTrue);
    expect(settings.flag('disableNova2027'), isTrue);
    final reset = AppearanceDraft(null)..reset(AppearanceConfig.seasonalKeys);
    expect(await reset.save(), isTrue);
    reset.dispose();
    await reopen();
    expect(settings.flag('disableSeasonal'), isFalse);
    expect(settings.flag('disableNova2027'), isFalse);
  });

  Widget app(Widget home, DateTime Function() now) => MaterialApp(
    theme: AppTheme.build(AppColors.dark),
    locale: const Locale('id'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, child) => NovaEventScope(now: now, child: child!),
    home: home,
  );

  testWidgets(
    'schedule ignores legacy overrides and respects master switches',
    (tester) async {
      settings.detach();
      await box.put('nchat_settings_v1:guest', {
        'version': 1,
        'device': {
          'account': {'seasonalMode': 'combined'},
        },
      });
      settings.attach(box, null);
      expect(settings.overridden('seasonalMode'), isFalse);
      var now = DateTime.utc(2026, 12, 31, 16, 59, 59);
      var taps = 0;
      final key = GlobalKey();
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Stack(
              children: [
                GestureDetector(
                  key: key,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const SizedBox(width: 200, height: 100),
                ),
                const SeasonalBannerDecoration(),
              ],
            ),
          ),
          () => now,
        ),
      );
      String? current() =>
          SeasonalScheduler.maybeOf(key.currentContext!)!.primary.value?.id;
      final target = find.byKey(key);
      final bounds = tester.getRect(target);
      expect(current(), isNull);
      now = DateTime.utc(2026, 12, 31, 17);
      await tester.pump(const Duration(seconds: 1));
      expect(current(), 'nova_day_01');
      await tester.tapAt(bounds.topLeft + const Offset(40, 25));
      expect(taps, 1);
      for (final flag in [
        'disableSeasonal',
        'dataSaver',
        'disableDecorations',
      ]) {
        await settings.update({flag: true});
        await tester.pump();
        expect(current(), isNull);
        await settings.update({flag: false});
        await tester.pump();
        expect(current(), 'nova_day_01');
      }
      now = DateTime.utc(2027, 1, 1, 17);
      await tester.pump(const Duration(days: 1));
      expect(current(), isNull);
      expect(tester.getRect(target), bounds);
      await tester.tapAt(tester.getCenter(target));
      expect(taps, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Home campaign and daily art have independent schedules and switches',
    (tester) async {
      final campaign = find.image(Nova2027Decoration.artwork);
      final daily = find.byType(NovaDayBadge);
      var now = DateTime.utc(2026, 12, 30, 16, 59, 59);
      await tester.pumpWidget(
        app(
          const Scaffold(
            body: Stack(
              children: [
                SizedBox(width: 260, height: 160),
                SeasonalBannerDecoration(),
                Nova2027Decoration(),
              ],
            ),
          ),
          () => now,
        ),
      );
      await tester.pump();
      expect(campaign, findsNothing);
      expect(daily, findsNothing);
      now = DateTime.utc(2026, 12, 30, 17);
      await tester.pump(const Duration(seconds: 1));
      expect(campaign, findsOneWidget);
      expect(daily, findsNothing);
      await settings.update({'disableNova2027': true});
      await tester.pump();
      expect(campaign, findsNothing);
      now = DateTime.utc(2026, 12, 31, 17);
      await tester.pump(const Duration(days: 1));
      expect(daily, findsOneWidget);
      await settings.update({'disableNova2027': false});
      await tester.pump();
      expect(daily, findsOneWidget);
      expect(campaign, findsNothing);
      await settings.update({'disableSeasonal': true});
      await tester.pump();
      expect(campaign, findsOneWidget);
      expect(daily, findsNothing);
      await settings.update({'dataSaver': true});
      await tester.pump();
      expect(campaign, findsNothing);
      await settings.update({'dataSaver': false, 'disableSeasonal': false});
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime.utc(2027, 1, 7, 17);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(campaign, findsNothing);
      expect(daily, findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'appearance picker saves and discards independent options without decorating Settings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      final launcher = GlobalKey();
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: launcher,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const NChatAppearancePage(),
                  ),
                ),
                child: const Text('Settings'),
              ),
            ),
          ),
          () => DateTime.utc(2027, 1, 1),
        ),
      );
      final loc = AppLocalizations.of(launcher.currentContext!);
      Future<void> open() async {
        await tester.tap(find.byKey(launcher));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(loc.nsSeasonal));
        await tester.pumpAndSettle();
      }

      Future<void> select(String name) async {
        await tester.tap(find.text(loc.nsSeasonal));
        await tester.pumpAndSettle();
        expect(find.byType(AppSheetOption), findsNWidgets(2));
        final option = find.descendant(
          of: find.byType(AppSheetOption),
          matching: find.text(name),
        );
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text(loc.nsNova2027), findsOneWidget);
      expect(find.byType(NovaDayBadge), findsNothing);
      expect(find.image(Nova2027Decoration.artwork), findsNothing);
      await select(loc.nciOff);
      expect(settings.flag('disableSeasonal'), isFalse);
      expect(settings.flag('disableNova2027'), isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.naDiscard));
      await tester.pumpAndSettle();
      expect(settings.flag('disableSeasonal'), isFalse);
      await open();
      await select(loc.nciOff);
      await tester.tap(find.byTooltip(loc.ncSave));
      await tester.pumpAndSettle();
      expect(settings.flag('disableSeasonal'), isTrue);
      final scheduler = SeasonalScheduler.maybeOf(launcher.currentContext!)!;
      expect(scheduler.primary.value, isNull);
      await open();
      await select(loc.nsAuto);
      expect(find.text(loc.nsNova2027), findsOneWidget);
      expect(settings.flag('disableSeasonal'), isTrue);
      await tester.tap(find.byTooltip(loc.ncSave));
      await tester.pumpAndSettle();
      expect(settings.flag('disableSeasonal'), isFalse);
      expect(scheduler.primary.value?.id, 'nova_day_01');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
