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
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/profile_customization/renderers/original_motion.dart';
import 'package:kumaanime/features/profile_customization/services/apng_decoder.dart';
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
    prefs.value = const DecorationPreferences(dataSaver: true);
    await tester.pump();
    expect(find.byType(OriginalMotion), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  if (const bool.fromEnvironment('NOVA_ORIGINALS')) {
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
