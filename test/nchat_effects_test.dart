import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/design_system/decorations/event_decoration.dart';
import 'package:kumaanime/core/design_system/decorations/nova_seasonal_decoration.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_cache.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_look.dart';
import 'package:kumaanime/features/nchat/settings/appearance/wallpaper.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'fixtures/profile_effect_catalog.dart';

Widget _host(Widget child, {bool reduced = false}) => MaterialApp(
  theme: AppTheme.build(AppColors.dark),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: NChatPerformanceScope(
    child: NChatPerformanceActivity(
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(375, 740),
          disableAnimations: reduced,
        ),
        child: Center(child: child),
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(NovaEventDecoration.loadCalendar);
  final settings = NChatSettings.instance;
  final visibility = VisibilityDetectorController.instance;
  setUp(() async {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    final previous = currentUserSettings;
    final interval = visibility.updateInterval;
    final box = await Hive.openBox('nchat-effects', bytes: Uint8List(0));
    currentUserSettings = SettingsModal(darkMode: true);
    visibility.updateInterval = Duration.zero;
    settings.attach(box, null);
    addTearDown(() async {
      visibility.updateInterval = interval;
      currentUserSettings = previous;
      settings.detach();
      await box.close();
    });
  });

  testWidgets('Lite keeps the avatar rim and seasonal banner without motion', (
    tester,
  ) async {
    await settings.update({'performanceMode': 'lite'});
    await tester.runAsync(DecorationCache.instance.load);
    final banner = NovaEventScope(
      now: () => DateTime(2027, 1, 1),
      child: NovaSeasonalDecoration.overlay(
        const SizedBox(width: 180, height: 96),
        placement: NovaBannerPlacement.homeEvent,
      ),
    );
    await tester.pumpWidget(_host(Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const NovaAvatarDecoration(
          size: 48,
          decorationId: 'cat',
          onProfile: true,
        ),
        banner,
      ],
    )));
    await tester.pump();
    await tester.pump();
    final frame = find.image(
      const AssetImage('assets/decorations/thumbnails/cat.webp'),
    );
    expect(tester.getSize(frame), const Size.square(48));
    final image = find.descendant(
      of: find.byWidget(banner),
      matching: find.byType(Image),
    );
    bool playing() =>
        TickerMode.getValuesNotifier(tester.element(image)).value.enabled;
    expect(playing(), isFalse);
    await settings.update({'performanceMode': 'high'});
    await tester.pump();
    await tester.pump();
    expect(playing(), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Lite shows a finite still without replaying on a tier change', (
    tester,
  ) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    addTearDown(() => cdn.catalog.value = previous);
    primeProfileEffects();
    await settings.update({'performanceMode': 'lite'});
    await tester.pumpWidget(
      _host(
        const NovaProfileEffectOverlay(
          effectId: aceEffect,
          duration: Duration(seconds: 2),
          child: SizedBox.expand(),
        ),
      ),
    );
    final still = find.descendant(
      of: find.byType(CosmeticArt),
      matching: find.byType(Image),
    );
    expect(still, findsOneWidget);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(still, findsNothing);
    await settings.update({'performanceMode': 'high'});
    await tester.pump();
    expect(find.byType(CosmeticArt), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('switching to Lite cancels moving nameplates, preserving identity', (
    tester,
  ) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    addTearDown(() => cdn.catalog.value = previous);
    primeProfileEffects();
    final art = cdn.catalog.value[aceEffect]!;
    const id = 'nameplate_cloud';
    cdn.catalog.value = {
      id: CosmeticItem(
        id,
        'Cloud',
        'Sky',
        DecorationSlot.nameplate,
        art.thumbnail,
        art.motion,
      ),
    };
    await settings.update({'performanceMode': 'balanced'});
    const identity = SizedBox(width: 240, height: 60, child: Text('Nova'));
    await tester.pumpWidget(_host(const NovaNameplate.preview(
      previewId: id,
      child: identity,
    )));
    final fade = find.descendant(
      of: find.byType(CosmeticArt),
      matching: find.byType(FadeTransition),
    );
    for (var i = 0; i < 40 && fade.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(fade, findsWidgets);
    final bounds = tester.getRect(find.text('Nova'));
    await settings.update({'performanceMode': 'lite'});
    await tester.pump();
    await tester.pump();
    expect(fade, findsNothing);
    expect(tester.getRect(find.text('Nova')), bounds);
    expect(find.descendant(
      of: find.byType(CosmeticArt),
      matching: find.byType(Image),
    ), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('wallpaper stops outside the viewport and respects live limits', (
    tester,
  ) async {
    await settings.update({'performanceMode': 'high'});
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final wallpaper = WallpaperSurface(
      look: NChatLook(const {'wallpaper': 'dynamic', 'blur': 16}, AppColors.dark),
    );
    final page = SizedBox(
      width: 375,
      height: 260,
      child: SingleChildScrollView(
        controller: scroll,
        child: Column(
          children: [
            SizedBox(height: 140, child: wallpaper),
            const SizedBox(height: 1600),
          ],
        ),
      ),
    );
    await tester.pumpWidget(_host(page));
    await tester.pump();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    final filters = find.descendant(
      of: find.byType(WallpaperSurface),
      matching: find.byType(ImageFiltered),
    );
    final full = tester.widget<ImageFiltered>(filters).imageFilter;
    scroll.jumpTo(300);
    await tester.pump();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await settings.update({'performanceMode': 'balanced'});
    await tester.pump();
    expect(tester.widget<ImageFiltered>(filters).imageFilter, isNot(full));
    await settings.update({'performanceMode': 'lite'});
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump();
    expect(filters, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(_host(page, reduced: true));
    await settings.update({'performanceMode': 'high'});
    await tester.pump();
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a badge loses its tilt when suspended, without replay on resume', (
    tester,
  ) async {
    await settings.update({'performanceMode': 'high'});
    await tester.runAsync(BadgeRegistry.instance.load);
    const badge = NovaBadgePreview(id: 'nova_god');
    final shine = find.descendant(
      of: find.byType(NovaBadgePreview),
      matching: find.byType(ShaderMask),
    );
    await tester.pumpWidget(_host(badge));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byWidget(badge)),
    );
    await gesture.moveBy(const Offset(32, 12));
    await tester.pump();
    expect(shine, findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await gesture.up();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(shine, findsNothing);
    await settings.update({'performanceMode': 'lite'});
    await tester.pumpAndSettle();
    await tester.drag(find.byWidget(badge), const Offset(32, 0));
    await tester.pump();
    expect(shine, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
