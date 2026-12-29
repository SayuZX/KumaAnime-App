import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/design_system/decorations/event_ornament.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_config.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_page.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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

  test('versioned calendar overrides local dates and rejects future formats', () {
    const remote =
        '{"v":1,"events":[{"id":"ramadan","startsAt":"2027-02-12T00:00Z","endsAt":"2027-02-14T00:00Z"}]}';
    final events = NovaEventDecoration.schedule(remote);
    expect(NovaEventDecoration.resolve(events, DateTime(2026, 12, 25)), isNull);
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
      ..edit({'mode': 'dark', 'seasonalMode': 'combined'});
    expect(await draft.save(), isTrue);
    expect(
      AppearanceConfig.exportTheme(draft.values),
      isNot(contains('seasonalMode')),
    );
    draft.dispose();
    await reopen();
    final restored = AppearanceDraft(null);
    expect(restored.get<String>('seasonalMode'), 'combined');
    restored.change('disableSeasonal', true);
    expect(await restored.save(), isTrue);
    restored.dispose();
    await reopen();
    expect(settings.flag('disableSeasonal'), isTrue);
    expect(settings.text('seasonalMode'), 'combined');
    final reset = AppearanceDraft(null)..reset(AppearanceConfig.seasonalKeys);
    expect(await reset.save(), isTrue);
    reset.dispose();
    await reopen();
    expect(settings.flag('disableSeasonal'), isFalse);
    expect(settings.text('seasonalMode'), 'auto');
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
    'midnight, manual override and master switches preserve layout and action',
    (tester) async {
      var now = DateTime(2026, 12, 25, 23, 59, 59);
      var taps = 0;
      final key = GlobalKey();
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                NovaEventCard(
                  onTap: () => taps++,
                  child: SizedBox(key: key, width: 180, height: 52),
                ),
                const NovaSettingsCard(child: Text('Menu')),
                const NovaChatCard(child: Text('Message')),
              ],
            ),
          ),
          () => now,
        ),
      );
      final target = find.byKey(key);
      final ornament = find.byType(NovaEventOrnament);
      String? current() => key.currentContext!.eventDecoration?.id;
      final bounds = tester.getRect(target);
      expect(current(), 'christmas');
      expect(ornament, findsOneWidget);
      expect(tester.getRect(ornament).overlaps(bounds), isFalse);
      await tester.tapAt(tester.getCenter(ornament));
      expect(taps, 1);
      now = DateTime(2026, 12, 26);
      await tester.pump(const Duration(seconds: 1));
      expect(current(), 'combined');
      now = DateTime(2026, 12, 31);
      await tester.pump(const Duration(days: 5));
      expect(current(), 'new_year');
      now = DateTime(2027, 1, 8);
      await tester.pump(const Duration(days: 8));
      expect(current(), isNull);
      expect(ornament, findsNothing);
      expect(tester.getRect(target), bounds);
      await settings.update({'seasonalMode': 'christmas'});
      await tester.pump();
      expect(current(), 'christmas');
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
        expect(current(), 'christmas');
      }
      await tester.tapAt(tester.getCenter(target));
      expect(taps, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('banner shimmer settles by 2.6s and obeys reduced motion', (
    tester,
  ) async {
    final banner = app(
      const Scaffold(body: NovaEventOrnament(banner: true)),
      () => DateTime(2026, 12, 31),
    );
    await tester.pumpWidget(banner);
    await tester.pump(const Duration(milliseconds: 650));
    final opacity = find.descendant(
      of: find.byType(NovaEventOrnament),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity).opacity, lessThan(1));
    await tester.pump(const Duration(milliseconds: 1950));
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pump(const Duration(milliseconds: 16));
    tester.binding.debugAssertNoTransientCallbacks(
      'Banner animation is still running',
    );
    await settings.update({'disableAnimations': true});
    await tester.pump();
    expect(opacity, findsNothing);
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
          () => DateTime(2026, 12, 25),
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
        final option = find.descendant(
          of: find.byType(AppSheetOption),
          matching: find.text(name),
        );
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      await open();
      await select(loc.nsFestiveCombined);
      expect(settings.text('seasonalMode'), 'auto');
      expect(find.text(loc.epPreview), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.naDiscard));
      await tester.pumpAndSettle();
      expect(settings.text('seasonalMode'), 'auto');
      await open();
      await select(loc.nsNewYear);
      await tester.tap(find.byTooltip(loc.ncSave));
      await tester.pumpAndSettle();
      expect(settings.text('seasonalMode'), 'new_year');
      expect(launcher.currentContext!.eventDecoration?.id, 'new_year');
      await open();
      await select(loc.nciOff);
      await tester.tap(find.byTooltip(loc.ncSave));
      await tester.pumpAndSettle();
      expect(settings.flag('disableSeasonal'), isTrue);
      expect(launcher.currentContext!.eventDecoration, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
