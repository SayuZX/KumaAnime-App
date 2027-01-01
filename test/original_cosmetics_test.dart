import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/widgets/decoration_details.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/profile_customization/animations/entrance.dart';
import 'package:kumaanime/features/profile_customization/renderers/original_motion.dart';
import 'package:kumaanime/features/profile_customization/services/apng_decoder.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'nova_capture.dart';

const _base = 'output/cosmetics/originals';

Map<String, CosmeticItem> _catalog() {
  final pin = jsonDecode(File('$_base/inventory.json').readAsStringSync())['catalogSha256'];
  final data = File('$_base/manifests/$pin.json').readAsBytesSync();
  expect(sha256.convert(data).toString(), pin);
  return CosmeticItem.decode(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final png = File('test/fixtures/nova_avatar_v2/original/bats.png').readAsBytesSync();
  final thumb = File('assets/decorations/thumbnails/bats.webp').readAsBytesSync();
  Map<String, Object> ref(String dir, Uint8List bytes) {
    final sha = sha256.convert(bytes).toString();
    return {'sha256': sha, 'path': '$dir/$sha.${dir == 'thumbnails' ? 'webp' : 'png'}', 'bytes': bytes.length};
  }
  final layer = <String, Object>{'motion': ref('profile-effects', png), 'start': 400,
    'duration': 900, 'loop': true, 'loopDelay': 300, 'zIndex': 102};
  final avatar = {'slot': 'avatar', 'id': 'avatar_bats', 'title': 'Bats', 'collection': 'Neon',
    'motion': ref('avatar-decorations', png), 'thumbnail': ref('thumbnails', thumb)};
  final effect = {'slot': 'effect', 'id': 'effect_bats', 'title': 'Bats', 'collection': 'Neon',
    'thumbnail': ref('thumbnails', thumb), 'layers': [layer, {...layer, 'start': 0, 'loop': false, 'zIndex': 101},
    {...layer, 'start': 13000, 'zIndex': 102}]};
  Uint8List manifest(List rows) => utf8.encode(jsonEncode({'version':'4', 'items': rows}));

  test('z-order is stable and each layer keeps independent half-open timing and delays', () {
    final layers = CosmeticItem.decode(manifest([effect])).values.single.layers;
    expect(layers.map((v) => v.start), [0, 400, 13000]);
    expect(layers.first.position(900), isNull);
    expect(layers[1].position(399), isNull);
    expect(layers[1].position(400), (cycle: 0, offset: 0));
    expect(layers[1].position(1299), (cycle: 0, offset: 899));
    expect(layers[1].position(1300), isNull);
    expect(layers[1].position(1599), isNull);
    expect(layers[1].position(1600), (cycle: 1, offset: 0));
    expect(layers.last.position(14205), (cycle: 1, offset: 5));
    for (final invalid in [
      {...layer, 'start': -1}, {...layer, 'duration': 0}, {...layer, 'loopDelay': -1},
      {...layer, 'loop': 'false'}, {...layer, 'motion': avatar['motion']},
      {...layer, 'motion': {...ref('profile-effects', png), 'path': '../other.png'}},
    ]) {
      expect(() => CosmeticItem.decode(manifest([{...effect, 'layers':[layer, invalid]}])), throwsFormatException);
    }
  });

  test('zero-delay gallery tracks stay mounted across the nominal duration', () {
    final item = CosmeticItem.decode(manifest([
      {...effect, 'layers': [{...layer, 'start': 4080, 'duration': 20000, 'loopDelay': 0}]},
    ])).values.single;
    final particles = item.layers.single;
    expect(particles.position(4079), isNull);
    expect(particles.position(24081), (cycle: 0, offset: 20001));
  });

  test('new release uses a hash path, keeps the previous verified catalog during outage', () async {
    final dir = await Directory.systemTemp.createTemp('nova-originals');
    addTearDown(() => dir.delete(recursive: true));
    final data = manifest([avatar, effect]);
    final pin = sha256.convert(data).toString();
    final paths = <String>[];
    final cdn = NovaCosmeticCdnService(
      cache: NovaCosmeticCacheManager(directory: dir),
      client: MockClient((request) async {
        paths.add(request.url.path);
        return request.url.path.endsWith('$pin.json') ? http.Response.bytes(data, 200) : http.Response('', 404);
      }),
    );
    addTearDown(cdn.dispose);
    final config = {'cdnBaseUrl': 'https://cdn.example.test', 'originalsSha256': pin};
    cdn.configure(config);
    await Future.wait([cdn.refresh(), cdn.refresh()]);
    expect(paths, ['/cosmetics/manifests/$pin.json']);
    expect(cdn.catalog.value['effect_bats']!.layers.length, 3);
    final shown = cdn.catalog.value;
    await cdn.refresh(force: true);
    expect(cdn.catalog.value, same(shown));
    cdn.configure({...config, 'originalsSha256': sha256.convert(thumb).toString()});
    await cdn.refresh();
    expect(cdn.failed, isTrue);
    expect(cdn.catalog.value.keys, ['avatar_bats','effect_bats']);
  });

  testWidgets('original overlays paint, loop, release on pause, and do not intercept interaction', (tester) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    final prefs = DecorationController.instance.settings;
    final priorSettings = currentUserSettings;
    addTearDown(() => currentUserSettings = priorSettings);
    final oldPrefs = prefs.value;
    addTearDown(() { cdn.catalog.value = previous; prefs.value = oldPrefs; });
    currentUserSettings = SettingsModal(darkMode: true);
    final item = CosmeticItem.decode(manifest([effect])).values.single;
    cdn.catalog.value = {item.id: item};
    cdn.primeForTest(item.motion, png);
    final key = GlobalKey();
    var taps = 0;
    await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox.square(dimension: 144,
      child: RepaintBoundary(key: key, child: NovaProfileEffectOverlay(
        effectId: item.id,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++, child: const SizedBox.expand()),
      )),
    ))));
    Future<bool> painted() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      image.dispose();
      for (var i = 3; i < data.lengthInBytes; i += 4) { if (data.getUint8(i) != 0) return true; }
      return false;
    }
    await tester.pump();
    for (int i = 0; i < 120 && tester.binding.transientCallbackCount == 0; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(await tester.runAsync(painted), isTrue);
    await tester.tapAt(tester.getCenter(find.byKey(key)));
    expect(taps, 1);
    await tester.pump(const Duration(milliseconds: 1250));
    expect(await tester.runAsync(painted), isFalse);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(await tester.runAsync(painted), isTrue);
    await tester.pump(const Duration(seconds: 8));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byType(OriginalMotion), findsNothing);
    prefs.value = const DecorationPreferences(dataSaver: true);
    await tester.pump();
    expect(find.byType(OriginalMotion), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a corrupt original falls back briefly without covering the profile permanently', (tester) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    final priorSettings = currentUserSettings;
    currentUserSettings = SettingsModal(darkMode: true);
    addTearDown(() {
      cdn.catalog.value = previous;
      currentUserSettings = priorSettings;
    });
    final corrupt = Uint8List(48);
    final item = CosmeticItem.decode(manifest([
      {...effect, 'layers': [{...layer, 'start': 0, 'motion': ref('profile-effects', corrupt)}]},
    ])).values.single;
    cdn.catalog.value = {item.id: item};
    cdn.primeForTest(item.motion, corrupt);
    cdn.primeForTest(item.thumbnail, thumb);
    await tester.pumpWidget(MaterialApp(home: NovaProfileEffectOverlay(
      effectId: item.id,
      child: const SizedBox.expand(),
    )));
    await tester.pump();
    await tester.pump();
    final still = find.descendant(of: find.byType(OriginalMotion), matching: find.byType(Image));
    expect(still, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(OriginalMotion), findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an overrun while preparing a visible profile defers rather than losing its entrance', (tester) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    final priorSettings = currentUserSettings;
    currentUserSettings = SettingsModal(darkMode: true);
    addTearDown(() {
      cdn.catalog.value = previous;
      currentUserSettings = priorSettings;
    });
    final item = CosmeticItem.decode(manifest([effect])).values.single;
    cdn.catalog.value = {item.id: item};
    cdn.primeForTest(item.motion, png);
    await tester.pumpWidget(MaterialApp(home: NovaProfileEffectOverlay(
      effectId: item.id,
      child: const SizedBox.expand(),
    )));
    final slow = ui.FrameTiming(vsyncStart: 0, buildStart: 0, buildFinish: 24000,
        rasterStart: 24000, rasterFinish: 25000, rasterFinishWallTime: 25000);
    tester.binding.platformDispatcher.onReportTimings!(List.filled(3, slow));
    final painted = find.descendant(of: find.byType(OriginalMotion), matching: find.byType(CustomPaint));
    await tester.pump(const Duration(seconds: 1));
    expect(painted, findsNothing);
    await tester.pump(const Duration(seconds: 4));
    for (var i = 0; i < 100 && painted.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(painted, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a waiting profile starts when its extra slot frees up behind a looping avatar', (tester) async {
    final started = <String>[];
    void avatar() => started.add('avatar');
    void first() => started.add('first');
    void row() => started.add('row');
    void second() => started.add('second');
    void request(VoidCallback start, {bool profile = false}) {
      CosmeticBudget.request(start, () => CosmeticBudget.release(start), limit: 1, priority: profile);
    }
    try {
      request(avatar);
      request(first, profile: true);
      request(row);
      request(second, profile: true);
      expect(started, ['avatar', 'first']);
      CosmeticBudget.release(first);
      await tester.pump();
      expect(started, ['avatar', 'first', 'second']);
    } finally {
      for (final start in [row, second, first, avatar]) {
        CosmeticBudget.release(start);
      }
      await tester.pump();
    }
  });

  testWidgets('a profile opened during a stall starts once after cooldown unless closed', (tester) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    final priorSettings = currentUserSettings;
    currentUserSettings = SettingsModal(darkMode: true);
    addTearDown(() {
      cdn.catalog.value = previous;
      currentUserSettings = priorSettings;
    });
    final item = CosmeticItem.decode(manifest([effect])).values.single;
    cdn.catalog.value = {item.id: item};
    cdn.primeForTest(item.motion, png);
    Widget page(int replay) => MaterialApp(home: NovaProfileEffectOverlay(
      effectId: item.id,
      playId: replay,
      child: const SizedBox.expand(),
    ));
    final painted = find.descendant(
      of: find.byType(OriginalMotion),
      matching: find.byType(CustomPaint),
    );
    final slow = ui.FrameTiming(vsyncStart: 0, buildStart: 0, buildFinish: 24000,
        rasterStart: 24000, rasterFinish: 25000, rasterFinishWallTime: 25000);
    await tester.pumpWidget(page(0));
    tester.binding.platformDispatcher.onReportTimings!(List.filled(3, slow));
    await tester.pump();
    await tester.pumpWidget(page(1));
    await tester.pump(const Duration(seconds: 1));
    expect(painted, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(page(2));
    await tester.pump(const Duration(seconds: 5));
    for (var i = 0; i < 100 && painted.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(painted, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('short profile viewports keep the frame at the banner edges', (tester) async {
    final cdn = NovaCosmeticCdnService.instance;
    final previous = cdn.catalog.value;
    final priorSettings = currentUserSettings;
    currentUserSettings = SettingsModal(darkMode: true);
    addTearDown(() {
      cdn.catalog.value = previous;
      currentUserSettings = priorSettings;
    });
    final item = CosmeticItem.decode(manifest([effect])).values.single;
    cdn.catalog.value = {item.id: item};
    cdn.primeForTest(item.motion, png);
    for (final height in [244.0, 735.0]) {
      await tester.pumpWidget(MaterialApp(home: Center(child: SizedBox(
        width: 375, height: height,
        child: NovaProfileEffectOverlay(effectId: item.id, child: const SizedBox.expand()),
      ))));
      final art = tester.getRect(find.byType(OriginalMotion));
      final viewport = tester.getRect(find.byType(NovaProfileEffectOverlay));
      expect(art.topLeft, viewport.topLeft);
      expect(art.width, viewport.width);
      expect(art.height, closeTo(375 * 880 / 450, .01));
    }
    await tester.pumpWidget(const SizedBox());
  });

  if (const bool.fromEnvironment('NOVA_ORIGINALS')) {
    testWidgets('Lava Lamp Pink and Slime paint distinct moving colors from the original layers', (tester) async {
      final items = _catalog();
      final cdn = NovaCosmeticCdnService.instance;
      final previous = cdn.catalog.value;
      final priorSettings = currentUserSettings;
      currentUserSettings = SettingsModal(darkMode: true);
      final controller = DecorationController.instance;
      final oldProducts = controller.items;
      final visibility = VisibilityDetectorController.instance;
      final interval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 812);
      addTearDown(() {
        cdn.catalog.value = previous;
        controller.items = oldProducts;
        currentUserSettings = priorSettings;
        visibility.updateInterval = interval;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.runAsync(loadNovaFonts);
      cdn.catalog.value = items;
      controller.items = DecorationRepository().merge(const [], items);
      final profile = UserProfile(displayName: 'Alya Rose', username: 'alyarose',
          bio: 'Reading a new chapter', bannerSeed: 73, themeId: 3);
      final overlay = find.descendant(
        of: find.byType(NovaProfileEffectLayer),
        matching: find.byWidgetPredicate((w) => w is RepaintBoundary && w.child is CosmeticProvider),
      );
      Future<int> visiblePixels(bool pink) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(overlay);
        final image = await boundary.toImage();
        try {
          final rgba = (await image.toByteData())!;
          var count = 0;
          for (var offset = 0; offset < rgba.lengthInBytes; offset += 4) {
            final red = rgba.getUint8(offset), green = rgba.getUint8(offset + 1);
            if ((pink ? red - green : green - red) > 40) count++;
          }
          return count;
        } finally {
          image.dispose();
        }
      }
      for (final (name, id, pink) in [
        ('Pink', 'effect_1343751620886007848', true),
        ('Slime', 'effect_1343751620906848297', false),
      ]) {
        final group = controller.groupsFor(DecorationSlot.effect, query: 'lava lamp ${name.toLowerCase()}');
        final product = group.single.single;
        expect(product.title, 'Lava Lamp ($name)');
        expect(product.id, id);
        final item = product.remote!;
        for (final layer in item.layers) {
          cdn.primeForTest(layer.motion, File('$_base/${layer.motion.path}').readAsBytesSync());
        }
        String selection(DecorationSlot slot) => slot == DecorationSlot.effect ? id : 'none';
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.build(AppColors.dark),
          locale: const Locale('id'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          debugShowCheckedModeBanner: false,
          home: Scaffold(body: SingleChildScrollView(
            child: DraftEffectViewport(
              effectId: id,
              settings: profile.profileEffect,
              replay: 0,
              complete: true,
              child: DraftProfileHeader(profile: profile, selection: selection, replay: 0),
            ),
          )),
        ));
        final canvas = find.descendant(of: find.byType(OriginalMotion), matching: find.byType(CustomPaint));
        for (var i = 0; i < 150; i++) {
          if (canvas.evaluate().isNotEmpty && find.byType(AppLoading).evaluate().isEmpty) break;
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        expect(find.byType(AppLoading), findsNothing);
        expect(canvas, findsOneWidget);
        final counts = <int>{};
        for (var i = 0; i < 35; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 18)));
          await tester.pump(const Duration(milliseconds: 84));
          if (i == 23) await captureNova(tester, 'profile-lava-$name');
          if (i.isOdd) {
            final count = (await tester.runAsync(() => visiblePixels(pink)))!;
            if (count > 100) counts.add(count);
          }
        }
        expect(counts.length, greaterThan(2), reason: name);
        await tester.pump(const Duration(milliseconds: 2300));
        expect(await tester.runAsync(() => visiblePixels(pink)), 0);
      }
      await tester.pumpWidget(const SizedBox());
    });

    test('all original avatars, layers, timing records and stable IDs resolve', () async {
      final items = _catalog();
      final originals = jsonDecode(File('$_base/inventory.json').readAsStringSync());
      final files = <String, Map>{for (final value in (originals['files'] as Map).values) value['sha256']: value};
      expect(items.keys, containsAll((originals['legacy'] as Map).values));
      expect(items.values.where((x) => x.slot == DecorationSlot.avatar).length, 726);
      expect(items.values.where((x) => x.slot == DecorationSlot.effect).length, 383);
      expect(items.values.expand((x) => x.layers).length, 827);
      expect(items.values.where((x) => x.slot == DecorationSlot.nameplate).length, 321);
      final assets = [for (final item in items.values) if (item.original)
        if (item.layers.isEmpty) item.motion else ...item.layers.map((l) => l.motion)];
      var frames = 0;
      for (final asset in assets) {
        final bytes = await File('$_base/${asset.path}').readAsBytes();
        final source = files[asset.sha256]!;
        final codec = await ApngDecoder.open(bytes, maxDimension: 144);
        try {
          expect(codec.frameCount, source['frames'], reason: asset.path);
          expect(codec.playCount, source['loops'], reason: asset.path);
          final full = const bool.fromEnvironment('NOVA_ALL_FRAMES');
          var us = 0;
          for (var i = 0; i < (full ? codec.frameCount : 1); i++) {
            final frame = await codec.nextFrame();
            us += frame.duration.inMicroseconds;
            frame.image.dispose();
            frames++;
          }
          if (full) expect(us, closeTo(source['durationUs'] as num, codec.frameCount / 2 + 1));
        } finally { codec.dispose(); }
      }
      print('Decoded $frames APNG frames across ${assets.length} original motion references');
    }, timeout: const Timeout(Duration(minutes: 30)));

    testWidgets('original avatar and layered effects share the live colored profile, not the shop', (tester) async {
      const effectId = 'effect_1202061510529257522';
      const avatarId = 'avatar_0f4f1b40921ce680b60007e94427d1f2';
      final cdn = NovaCosmeticCdnService.instance;
      final previous = cdn.catalog.value;
      final visibility = VisibilityDetectorController.instance;
      final interval = visibility.updateInterval;
      final priorSettings = currentUserSettings;
      visibility.updateInterval = Duration.zero;
      currentUserSettings = SettingsModal(darkMode: true);
      final profile = UserProfile(displayName: 'Alya Rose', username: 'alyarose',
          bio: 'Reading a new chapter', bannerSeed: 73, themeId: 3)
        ..accentColor = Colors.red.toARGB32();
      final controller = DecorationController.instance;
      final originalProducts = controller.items;
      final selected = controller.selectedEffectId;
      addTearDown(() {
        cdn.catalog.value = previous;
        controller.items = originalProducts;
        visibility.updateInterval = interval;
        currentUserSettings = priorSettings;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final items = _catalog();
      final decoration = items[avatarId]!;
      final effect = items[effectId]!;
      await tester.runAsync(() async {
        await loadNovaFonts();
        await DecorationRepository().catalog();
      });
      cdn.catalog.value = items;
      controller.items = DecorationRepository().merge(const [], items);
      for (final asset in [decoration.thumbnail, decoration.motion, effect.thumbnail,
          ...effect.layers.map((layer) => layer.motion)]) {
        cdn.primeForTest(asset, File('$_base/${asset.path}').readAsBytesSync());
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(AppColors.dark),
        debugShowCheckedModeBanner: false,
        locale: const Locale('id'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: DecorationDetails(
          item: controller.productFor(DecorationSlot.effect, effectId)!,
          profile: profile,
          selection: (slot) => slot == DecorationSlot.avatar ? avatarId : 'none',
        ),
      ));
      final loc = AppLocalizations.of(tester.element(find.byType(DecorationDetails)));
      final motion = find.byType(OriginalMotion);
      final effectCanvas = find.byWidgetPredicate((w) => w is OriginalMotion && w.item.id == effectId);
      final profileBounds = find.byType(NovaProfileEffectOverlay);
      final cover = find.byType(NovaProfileBanner);
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (motion.evaluate().length == 2 &&
            find.descendant(of: motion, matching: find.byType(CustomPaint)).evaluate().length >= 2 &&
            find.byType(AppLoading).evaluate().isEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      }
      expect(motion, findsNWidgets(2));
      expect(tester.widget<NovaAvatarDecoration>(find.byType(NovaAvatarDecoration)).decorationId, avatarId);
      expect(tester.widget<NovaProfileBanner>(cover).edgeColor, isNotNull);
      final frame = tester.getRect(effectCanvas);
      expect(frame.topLeft, tester.getTopLeft(cover));
      expect(frame.right, closeTo(tester.getTopRight(cover).dx, .01));
      expect(frame.overlaps(tester.getRect(find.text(effect.collection))), isFalse);
      expect(tester.getRect(profileBounds).bottom, closeTo(frame.bottom, .01));
      expect(tester.getCenter(find.byType(NovaAvatarOverlay)).dy, closeTo(tester.getBottomLeft(cover).dy, .01));
      if (const String.fromEnvironment('NOVA_CAPTURE_DIR').isNotEmpty) {
        await tester.pump();
        for (var i = 0; i < 35; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 32));
        }
        await captureNova(tester, 'profile-originals');
      }
      await tester.tap(find.byTooltip(loc.epReplayPreview));
      await tester.pump();
      expect(tester.getRect(effectCanvas), frame);
      expect(controller.selectedEffectId, selected);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('full Nova Store uses only visible original thumbnails', (tester) async {
      final cdn = NovaCosmeticCdnService.instance;
      final previous = cdn.catalog.value;
      final visibility = VisibilityDetectorController.instance;
      final interval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      final items = _catalog();
      final priorSettings = currentUserSettings;
      addTearDown(() {
        cdn.catalog.value = previous;
        visibility.updateInterval = interval;
        currentUserSettings = priorSettings;
      });
      currentUserSettings = SettingsModal(darkMode: true);
      final controller = DecorationController.instance;
      await tester.runAsync(() async {
        await loadNovaFonts();
        await DecorationRepository().catalog();
      });
      cdn.catalog.value = items;
      for (final item in items.values.take(20)) {
        cdn.primeForTest(item.thumbnail, File('$_base/${item.thumbnail.path}').readAsBytesSync());
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(AppColors.dark),
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: const NovaCosmeticPicker(name: 'Nova'),
      ));
      await tester.pumpAndSettle();
      expect(controller.items.length, 1430);
      expect(find.text('Snow Flurries'), findsOneWidget);
      expect(find.byType(OriginalMotion), findsNothing);
      for (final element in find.byType(Image).evaluate().toList()) {
        await tester.runAsync(() => precacheImage((element.widget as Image).image, element));
      }
      await tester.pumpAndSettle();
      await captureNova(tester, 'nova-store-originals');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
