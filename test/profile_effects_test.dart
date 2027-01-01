import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_cache.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_service.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/features/profile_customization/renderers/original_motion.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_avatar_decoration.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_frame.dart';
import 'package:kumaanime/features/cosmetics/services/cosmetic_cdn_service.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/features/profile_effects/profile_effect_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileEffects.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'fixtures/profile_effect_catalog.dart';

const _screenshots = bool.fromEnvironment('PROFILE_SCREENSHOTS');

class _Selections extends DecorationService {
  final streams = <String, StreamController<DecorationSnapshot?>>{};
  @override
  DecorationSession get session => (uid: 'owner', member: true);
  @override
  Stream<Map<String, dynamic>?> config() => const Stream.empty();
  @override
  Stream<DecorationSnapshot?> selection(String uid) => streams
      .putIfAbsent(uid, StreamController<DecorationSnapshot?>.broadcast)
      .stream;

  void choose(String uid, String effect, [String avatar = 'none']) {
    streams[uid]!.add((
      avatar: (id: avatar, until: null),
      effect: (id: effect, until: null),
      nameplate: null,
    ));
  }
}

Widget _host(Widget child, {bool reduced = false, double scale = 1}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(appTheme),
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduced,
          textScaler: TextScaler.linear(scale),
        ),
        child: child,
      ),
    );

Future<void> _prepare(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(375, 812);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.runAsync(DecorationCache.instance.load);
  primeProfileEffects();
}

Finder get _fade => find.descendant(
  of: find.byType(CosmeticArt),
  matching: find.byType(FadeTransition),
);

Future<void> _waitForMotion(WidgetTester tester) async {
  for (var i = 0; i < 30 && _fade.evaluate().isEmpty; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  await tester.pump();
  expect(_fade, findsWidgets);
}

Future<Uint8List> _pixels(
  WidgetTester tester,
  GlobalKey key, [
  String? label,
]) async {
  return (await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    try {
      if (_screenshots && label != null) {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = await File('output/profile-effects/v3/$label.png')
            .create(recursive: true);
        await file.writeAsBytes(png!.buffer.asUint8List());
      }
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Selections service;
  late DecorationController controller;
  setUp(() {
    appTheme = AppColors.dark;
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    service = _Selections();
    controller = DecorationController(service);
    DecorationController.testController = controller;
  });
  tearDown(() async {
    DecorationController.testController = null;
    controller.dispose();
    for (final stream in service.streams.values) {
      await stream.close();
    }
    NovaCosmeticCdnService.instance.catalog.value = const {};
  });

  testWidgets(
    'V3.1 effects fade to transparent and release their entire layer',
    (tester) async {
      await _prepare(tester);
      final key = GlobalKey();
      for (final id in [aceEffect, sweetheartEffect]) {
        await tester.pumpWidget(
          _host(
            RepaintBoundary(
              key: key,
              child: NovaProfileEffectOverlay(
                effectId: id,
                playId: id,
                duration: const Duration(seconds: 2),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        await _waitForMotion(tester);
        double opacity() =>
            tester.widget<FadeTransition>(_fade.last).opacity.value;
        await tester.pump(const Duration(milliseconds: 1500));
        expect(opacity(), 1);
        await tester.pump(const Duration(milliseconds: 400));
        expect(opacity(), inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        expect(_fade, findsNothing);
        expect(find.byType(CosmeticArt), findsNothing);
        expect(
          (await _pixels(tester, key)).any((value) => value != 0),
          isFalse,
        );
        await tester.pump(const Duration(seconds: 6));
        expect(find.byType(CosmeticArt), findsNothing);
        expect(tester.binding.transientCallbackCount, 0);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'only explicit preview replay and remount replay, not scroll, resize, tab or resume',
    (tester) async {
      await _prepare(tester);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      var taps = 0;
      Widget page({
        bool active = true,
        bool reduced = false,
        int replay = 0,
        int seconds = 1,
        double intensity = 1,
      }) => _host(
        NovaProfileEffectOverlay(
          effectId: aceEffect,
          playId: replay,
          active: active,
          duration: Duration(seconds: seconds),
          intensity: intensity,
          child: SingleChildScrollView(
            controller: scroll,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox(width: 375, height: 1800),
            ),
          ),
        ),
        reduced: reduced,
      );
      Future<void> open(Widget widget) async {
        await tester.pumpWidget(widget);
        await tester.pump();
      }

      int ticks() => tester.binding.transientCallbackCount;
      await open(page());
      await _waitForMotion(tester);
      expect(ticks(), 1);
      await tester.tapAt(const Offset(12, 12));
      expect(taps, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(ticks(), 0);
      scroll.jumpTo(300);
      await tester.pump();
      expect(scroll.offset, 300);
      tester.view.physicalSize = const Size(812, 375);
      await open(page(seconds: 5, intensity: .5));
      expect(scroll.offset, 300);
      expect(ticks(), 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(ticks(), 0);
      await open(page(active: false));
      await open(page(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(CosmeticArt), findsNothing);
      expect(ticks(), 0);
      await open(page(replay: 1));
      await _waitForMotion(tester);
      expect(ticks(), 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(ticks(), 0);
      await open(page(replay: 2, reduced: true));
      await open(page(replay: 2));
      expect(ticks(), 0);
      await tester.pumpWidget(const SizedBox());
      await open(page());
      await _waitForMotion(tester);
      expect(ticks(), 1);
      await tester.pumpWidget(const SizedBox());
      expect(ticks(), 0);
    },
  );

  testWidgets(
    'parallax changes only the interactive layer; no frame when disabled',
    (tester) async {
      await _prepare(tester);
      final key = GlobalKey();
      for (final interactive in [false, true]) {
        await tester.pumpWidget(
          _host(
            RepaintBoundary(
              key: key,
              child: NovaProfileEffectOverlay(
                effectId: aceEffect,
                playId: interactive,
                interactive: interactive,
                child: const ColoredBox(color: Colors.transparent),
              ),
            ),
          ),
        );
        await _waitForMotion(tester);
        final touch = await tester.startGesture(const Offset(12, 30));
        await tester.pump(const Duration(seconds: 1));
        final transform = find.descendant(
          of: find.byType(CosmeticArt),
          matching: find.byType(Transform),
        );
        if (interactive) {
          expect(
            tester.widget<Transform>(transform).transform.getTranslation().x,
            lessThan(0),
          );
        } else {
          expect(transform, findsNothing);
        }
        await touch.up();
        await tester.pump(const Duration(seconds: 5));
        expect((await _pixels(tester, key)).any((v) => v != 0), isFalse);
      }
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'own and peer snapshots respect shared preferences without restarting or leaking selection into chat',
    (tester) async {
      await _prepare(tester);
      final key = GlobalKey();
      const body = SizedBox.expand();
      Widget peer(Map<String, dynamic>? data) => _host(
        RepaintBoundary(
          key: key,
          child: ProfileEffectOverlay.peer(
            uid: 'friend',
            document: data,
            child: body,
          ),
        ),
      );
      await tester.pumpWidget(
        _host(const ProfileEffectOverlay(uid: 'owner', child: body)),
      );
      service.choose('owner', 'effect_neon');
      await tester.pump();
      await tester.pump();
      expect(find.byType(CosmeticArt), findsNothing);
      service.choose('owner', aceEffect);
      await _waitForMotion(tester);
      await tester.pump(const Duration(seconds: 3));
      service.choose('owner', sweetheartEffect);
      await tester.pump();
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(peer(null));
      service.choose('friend', sweetheartEffect, 'cat');
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(
        peer({
          'profileEffect': const ProfileEffectSettings(seconds: 2).toMap(),
        }),
      );
      await _waitForMotion(tester);
      final motion = find.descendant(
        of: find.byType(CosmeticArt),
        matching: find.byType(CosmeticFrame),
      );
      // Both V3.1 clips open with a transparent frame. Wait for the native
      // decoder to deliver the next image before inspecting painted pixels.
      final first = tester.widget<CosmeticFrame>(motion).image;
      await tester.pump(const Duration(seconds: 1));
      for (
        var i = 0;
        i < 30 && tester.widget<CosmeticFrame>(motion).image == first;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect((await _pixels(tester, key)).any((v) => v != 0), isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect((await _pixels(tester, key)).any((v) => v != 0), isFalse);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pumpWidget(const SizedBox());
      expect(service.streams['friend']!.hasListener, isFalse);
      for (final pref in [
        const DecorationPreferences(reduceMotion: true),
        const DecorationPreferences(batterySaver: true),
        const DecorationPreferences(enabled: false),
      ]) {
        controller.settings.value = pref;
        await tester.pumpWidget(peer({}));
        service.choose('friend', sweetheartEffect);
        await tester.pumpAndSettle();
        expect(_fade, findsNothing);
        expect(find.byType(CosmeticArt), findsNothing);
        controller.settings.value = const DecorationPreferences();
        await tester.pump();
        expect(tester.binding.transientCallbackCount, 0);
        await tester.pumpWidget(const SizedBox());
      }
      Widget row(String uid) => _host(
        Center(
          child: FluentAvatar(userId: uid, avatar: '', name: uid, inChat: true),
        ),
        reduced: true,
      );
      service.choose('owner', aceEffect, 'headset');
      await tester.pumpWidget(row('owner'));
      await tester.pump();
      expect(
        tester
            .widget<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration))
            .decorationId,
        'headset',
      );
      await tester.pumpWidget(row('friend'));
      service.choose('friend', sweetheartEffect, 'cat');
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration))
            .decorationId,
        'cat',
      );
      expect(find.byType(NovaProfileEffectOverlay), findsNothing);
      controller.settings.value = const DecorationPreferences(
        showInChat: false,
      );
      await tester.pump();
      expect(tester.getSize(find.byType(ClipOval).first).width, 48);
      await tester.pumpWidget(const SizedBox());
      expect(service.streams['friend']!.hasListener, isFalse);
    },
  );

  testWidgets('a live peer shows healthy APNG layers only after profile and publication arrive', (tester) async {
    await _prepare(tester);
    final cdn = NovaCosmeticCdnService.instance;
    final legacy = cdn.catalog.value[aceEffect]!;
    final bytes = File('test/fixtures/nova_avatar_v2/original/bats.png').readAsBytesSync();
    final bad = Uint8List(32);
    CosmeticAsset prime(Uint8List data) {
      final hash = sha256.convert(data).toString();
      final asset = CosmeticAsset('profile-effects/$hash.png', hash, data.length);
      cdn.primeForTest(asset, data);
      return asset;
    }
    final motion = prime(bytes);
    final broken = prime(bad);
    CosmeticLayer track(CosmeticAsset asset) => CosmeticLayer(
      motion: asset, start: 0, duration: 1000, loop: true, loopDelay: 0, zIndex: 100,
    );
    final item = CosmeticItem(aceEffect, legacy.title, legacy.collection,
        DecorationSlot.effect, legacy.thumbnail, motion, layers: [track(motion), track(broken)]);
    cdn.catalog.value = const {};
    final key = GlobalKey();
    Widget page(Map<String, dynamic>? data) => _host(RepaintBoundary(
      key: key,
      child: ProfileEffectOverlay.peer(uid: 'friend', document: data, child: const SizedBox.expand()),
    ));
    await tester.pumpWidget(page(null));
    service.choose('friend', aceEffect);
    await tester.pump();
    expect(find.byType(OriginalMotion), findsNothing);
    final document = {'profileEffect': const ProfileEffectSettings(seconds: 2).toMap()};
    await tester.pumpWidget(page(document));
    await tester.pump(const Duration(seconds: 3));
    cdn.catalog.value = {aceEffect: item};
    final paint = find.descendant(of: find.byType(OriginalMotion), matching: find.byType(CustomPaint));
    for (var i = 0; i < 70 && paint.evaluate().isEmpty; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(paint, findsOneWidget);
    await tester.pump();
    expect((await _pixels(tester, key)).any((v) => v != 0), isTrue);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(OriginalMotion), findsNothing);
    await tester.pumpWidget(page(document));
    cdn.catalog.value = {aceEffect: item};
    await tester.pump();
    expect(find.byType(OriginalMotion), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(service.streams['friend']!.hasListener, isFalse);
  });

  testWidgets('only live selection can equip a remote avatar on a public portrait', (
    tester,
  ) async {
    await _prepare(tester);
    Widget portrait(String? uid) => _host(
      Center(
        child: FluentAvatar(
          userId: uid,
          draftPhoto: true,
          avatar: '',
          name: 'Rin',
          decorationId: 'avatar_rain',
          decorationUrl: 'https://example.invalid/untrusted.webp',
        ),
      ),
      reduced: true,
    );
    await tester.pumpWidget(portrait('visitor'));
    expect(find.byType(NovaAvatarDecoration), findsNothing);
    expect(tester.getSize(find.byType(ClipOval)), const Size.square(48));
    service.choose('visitor', 'none', 'avatar_rain');
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration)).decorationId,
      'avatar_rain',
    );
    service.choose('visitor', 'none');
    await tester.pump();
    await tester.pump();
    expect(find.byType(NovaAvatarDecoration), findsNothing);
    expect(tester.getSize(find.byType(ClipOval)), const Size.square(48));
    await tester.pumpWidget(portrait(null));
    expect(service.streams['visitor']!.hasListener, isFalse);
    expect(find.byType(NovaAvatarDecoration), findsNothing);
    expect(find.text('R'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('removed effect leaves a usable draft without fake replay', (
    tester,
  ) async {
    await _prepare(tester);
    await tester.pumpWidget(
      _host(
        ProfileEffectPreview(
          profile: UserProfile(displayName: 'Nova'),
          name: 'Nova',
          effectId: 'effect_kyoto',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nova'), findsOneWidget);
    expect(find.text('Replay Preview'), findsNothing);
    expect(find.byType(CosmeticArt), findsNothing);
    expect(find.byType(Slider), findsNWidgets(2));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'preview controls, replay, reduced motion and responsive layouts',
    (tester) async {
      await _prepare(tester);
      if (_screenshots) {
        await tester.runAsync(() async {
          for (final (font, path) in [
            ('NotoSans', 'lib/assets/fonts/NotoSans-Regular.ttf'),
            ('Inter', 'lib/assets/fonts/Inter-Bold.ttf'),
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ]) {
            await (FontLoader(font)..addFont(rootBundle.load(path))).load();
          }
        });
      }
      final key = GlobalKey();
      final profile = UserProfile(displayName: 'Nova', customStatus: 'Online');
      Widget preview(double scale) => RepaintBoundary(
        key: key,
        child: _host(
          ProfileEffectPreview(
            profile: profile,
            name: 'Nova',
            effectId: aceEffect,
          ),
          scale: scale,
        ),
      );
      final detector = VisibilityDetectorController.instance;
      final interval = detector.updateInterval;
      detector.updateInterval = Duration.zero;
      addTearDown(() => detector.updateInterval = interval);
      await tester.pumpWidget(preview(1));
      await _waitForMotion(tester);
      final layer = find.byType(NovaProfileEffectOverlay);
      expect(tester.getBottomLeft(layer).dy, lessThan(tester.getTopLeft(find.text('Replay Preview')).dy));
      expect(find.descendant(of: layer, matching: find.byType(Slider)), findsNothing);
      await tester.pump(const Duration(milliseconds: 1200));
      await _pixels(tester, key, 'preview');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replay Preview'));
      await _waitForMotion(tester);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      await tester.pumpAndSettle();
      final duration = find.byType(Slider).first;
      final intensity = find.byType(Slider).last;
      await tester.tapAt(tester.getCenter(duration) + const Offset(120, 0));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(intensity));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Parallax'));
      await tester.tap(find.text('Parallax'));
      await tester.pumpAndSettle();
      final frame = tester.widget<NovaProfileEffectOverlay>(
        find.byType(NovaProfileEffectOverlay),
      );
      expect(frame.duration.inSeconds, inInclusiveRange(2, 6));
      expect(frame.intensity, .5);
      expect(frame.interactive, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.ensureVisible(find.text('Reduce motion'));
      await tester.tap(find.text('Reduce motion'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NovaProfileEffectOverlay>(
              find.byType(NovaProfileEffectOverlay),
            )
            .duration,
        Duration.zero,
      );
      for (final (size, scale, label) in [
        (const Size(812, 375), 1.0, 'landscape'),
        (const Size(320, 640), 2.0, 'large-text'),
        (const Size(1024, 768), 1.0, 'tablet'),
      ]) {
        tester.view.physicalSize = size;
        appTheme = AppColors.light;
        await tester.pumpWidget(preview(scale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _pixels(tester, key, label);
      }
      expect(find.byType(CosmeticArt), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
