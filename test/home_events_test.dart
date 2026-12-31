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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(NovaEventDecoration.loadCalendar);
  final settings = NChatSettings.instance;
  late Box box;
  setUp(() async {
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

  test('remote switch and explicit schedule override installed artwork', () {
    const custom =
        '[{"id":"nova_2027","startsAt":"2027-01-01T00:00Z","endsAt":"2027-01-02T00:00Z"}]';
    expect(
      NovaEventDecoration.schedule('[]', enabled: false, installed: custom),
      isEmpty,
    );
    expect(NovaEventDecoration.schedule(custom, enabled: false), isEmpty);
    expect(
      NovaEventDecoration.schedule('[]', installed: custom).single.startsAt,
      DateTime.utc(2027),
    );
    expect(
      NovaEventDecoration.schedule('{"v":1,"events":[]}', installed: custom),
      isEmpty,
    );
    expect(
      NovaEventDecoration.schedule(
        custom.replaceFirst('{', '{"enabled":false,'),
      ),
      isEmpty,
    );
    for (final id in ['christmas', 'combined', 'new_year']) {
      expect(
        NovaEventDecoration.schedule(custom.replaceFirst('nova_2027', id)),
        isEmpty,
      );
    }
  });

  test('a calendar limits a campaign to configured Home placements', () {
    const raw = '{"v":1,"events":[{"id":"nova_2027","startsAt":"2027-01-01T00:00:00Z",'
        '"endsAt":"2027-01-02T00:00:00Z","banners":["homePromotion","profile","subscription"]}]}';
    final events = NovaEventDecoration.schedule(raw);
    expect(events.single.banners, {NovaBannerPlacement.homePromotion});
    expect(NovaEventDecoration.schedule(raw.replaceAll('homePromotion', 'clan')), isEmpty);
    expect(NovaEventDecoration.resolve(events, DateTime.utc(2027, 1, 1)), isNotNull);
    expect(NovaEventDecoration.resolve(events, DateTime.utc(2027, 1, 2)), isNull);
  });

  test('versioned calendar overrides local dates and rejects future formats', () {
    const remote =
        '{"v":1,"events":[{"id":"ramadan","startsAt":"2027-02-12T00:00Z","endsAt":"2027-02-14T00:00Z"}]}';
    final events = NovaEventDecoration.schedule(remote);
    expect(NovaEventDecoration.resolve(events, DateTime(2026, 12, 31)), isNull);
    expect(
      NovaEventDecoration.resolve(events, DateTime.utc(2027, 2, 12))?.id,
      'ramadan',
    );
    expect(
      NovaEventDecoration.resolve(events, DateTime.utc(2027, 2, 14)),
      isNull,
    );
    expect(
      NovaEventDecoration.schedule(remote.replaceFirst('"v":1', '"v":2')),
      isEmpty,
    );
    expect(NovaEventDecoration.schedule('{"v":1,"events":[]}'), isEmpty);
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
    final draft = AppearanceDraft(null)
      ..edit({'mode': 'dark', 'disableSeasonal': true});
    expect(await draft.save(), isTrue);
    expect(
      AppearanceConfig.exportTheme(draft.values),
      isNot(contains('disableSeasonal')),
    );
    draft.dispose();
    await reopen();
    expect(settings.flag('disableSeasonal'), isTrue);
    final reset = AppearanceDraft(null)..reset(AppearanceConfig.seasonalKeys);
    expect(await reset.save(), isTrue);
    reset.dispose();
    await reopen();
    expect(settings.flag('disableSeasonal'), isFalse);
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
      var now = DateTime(2026, 12, 30, 23, 59, 59);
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
                const NovaSeasonalDecoration(placement: NovaBannerPlacement.homeContent),
              ],
            ),
          ),
          () => now,
        ),
      );
      String? current() => key.currentContext!.eventDecoration?.id;
      final target = find.byKey(key);
      final bounds = tester.getRect(target);
      expect(current(), isNull);
      now = DateTime(2026, 12, 31);
      await tester.pump(const Duration(seconds: 1));
      expect(current(), 'nova_2027');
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
        expect(current(), 'nova_2027');
      }
      now = DateTime(2027, 1, 8);
      await tester.pump(const Duration(days: 8));
      expect(current(), isNull);
      expect(tester.getRect(target), bounds);
      await tester.tapAt(tester.getCenter(target));
      expect(taps, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('upcoming preview respects data and decoration limits', (
    tester,
  ) async {
    final draft = AppearanceDraft(null);
    addTearDown(draft.dispose);
    await tester.pumpWidget(
      app(
        Scaffold(body: NovaDecorationSettings(draft: draft)),
        () => DateTime(2026, 12, 25),
      ),
    );
    final preview = find.textContaining('Nova 2027');
    expect(preview, findsOneWidget);
    expect(tester.element(preview).eventDecoration, isNull);
    for (final flag in ['dataSaver', 'disableDecorations']) {
      await settings.update({flag: true});
      await tester.pump();
      expect(preview, findsNothing);
      await settings.update({flag: false});
      await tester.pump();
      expect(preview, findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'appearance picker previews without committing, saves and discards through system back',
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
          () => DateTime(2026, 12, 31),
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
      final preview = find.text(
        loc.nsEventPreview(
          loc.nsNova2027,
          DateTime(2026, 12, 31),
          DateTime(2027, 1, 7),
        ),
      );
      expect(preview, findsOneWidget);
      await select(loc.nciOff);
      expect(settings.flag('disableSeasonal'), isFalse);
      expect(preview, findsNothing);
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
      expect(launcher.currentContext!.eventDecoration, isNull);
      await open();
      await select(loc.nsAuto);
      expect(preview, findsOneWidget);
      expect(settings.flag('disableSeasonal'), isTrue);
      await tester.tap(find.byTooltip(loc.ncSave));
      await tester.pumpAndSettle();
      expect(settings.flag('disableSeasonal'), isFalse);
      expect(launcher.currentContext!.eventDecoration?.id, 'nova_2027');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
