import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRemoteSticker.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatStickerSlots.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _Resolver extends Fake implements TelegramStickerService {
  @override
  Future<String?> resolve(String reference) async => 'https://cdn.example/qa/$reference.webp';
}

class _Radios extends ConnectivityPlatform {
  final events = StreamController<List<ConnectivityResult>>.broadcast(sync: true);
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => events.stream;
}

void main() {
  test('offscreen rows release slots and queued video is notified outside build', () async {
    var notifications = 0;
    final first = NChatStickerSlots(() {});
    final second = NChatStickerSlots(() => notifications++);
    final other = NChatStickerSlots(() {});
    addTearDown(first.release);
    addTearDown(second.release);
    addTearDown(other.release);
    expect(first.request(true, NChatTier.balanced, video: true), isTrue);
    expect(second.request(true, NChatTier.balanced, video: true), isFalse);
    expect(other.request(true, NChatTier.balanced), isTrue);
    expect(first.request(false, NChatTier.balanced), isFalse);
    expect(notifications, 0);
    await Future<void>.value();
    expect(notifications, 1);
    expect(second.request(true, NChatTier.balanced, video: true), isTrue);
    expect(other.request(true, NChatTier.lite), isFalse);
    expect(second.request(true, NChatTier.lite, video: true), isTrue);
  });

  testWidgets('a failed import recovers on Wi-Fi to mobile and detaches its network listener', (tester) async {
    final previous = ConnectivityPlatform.instance;
    final radio = _Radios();
    ConnectivityPlatform.instance = radio;
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    addTearDown(() async {
      ConnectivityPlatform.instance = previous;
      await radio.events.close();
      await box.close();
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final bytes = (await tester.runAsync(() => File('lib/assets/images/ghost.png').readAsBytes()))!;
    final requests = <String>[];
    var available = false;
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NChatRemoteSticker(
        reference: 'tg:handover', thumbnail: 'tg:handover_thumb', size: 80,
        animate: false, telegram: _Resolver(),
      ))));
      Future<void> drain(int count) async {
        for (var i = 0; i < 90; i++) {
          await tester.runAsync(() => File('lib/assets/images/ghost.png').readAsBytes());
          await tester.pump(const Duration(milliseconds: 100));
          if (requests.length >= count && find.byType(CircularProgressIndicator).evaluate().isEmpty &&
              radio.events.hasListener != available) return;
        }
        fail('Transfer stuck after ${requests.length} requests');
      }
      await drain(2);
      expect(requests, ['handover_thumb.webp', 'handover.webp']);
      expect(radio.events.hasListener, isTrue);
      radio.events.add([ConnectivityResult.wifi]);
      await drain(4);
      expect(requests, hasLength(4));
      expect(find.byType(Image), findsNothing);
      available = true;
      radio.events.add([ConnectivityResult.mobile]);
      await drain(5);
      expect(requests.last, 'handover_thumb.webp');
      expect(find.byType(Image), findsOneWidget);
      expect(radio.events.hasListener, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient.streaming((request, _) async {
      requests.add(request.url.pathSegments.last);
      return available ? http.StreamedResponse(Stream.value(bytes), 200, contentLength: bytes.length)
          : http.StreamedResponse(const Stream.empty(), 400);
    }));
  });

  testWidgets('GIF and animated WebP produce one transparent, aspect-correct picker frame', (tester) async {
    const samples = {
      'gif': 'R0lGODlhCAAEAPABAAAAAP///yH/C05FVFNDQVBFMi4wAwEAAAAh+QQBCgAAACwAAAAACAAEAAAC'
          'B4R/EWjKbwoAIfkEAQoAAAAsAAAAAAgABAAAAgeEjxeRsH0KADs=',
      'webp': 'UklGRowAAABXRUJQVlA4WAoAAAASAAAABwAAAwAAQU5JTQYAAAD/////AABBTk1GLAAAAAAAAAAA'
          'AAIAAAIAAGQAAANWUDhMFAAAAC8CgAAQDzD/8z//8x/wGIOI/ocBQU5NRiwAAAACAAAAAAACAAAC'
          'AABkAAAAVlA4TBQAAAAvAoAAEA8w//M///Mf8BiDiP6HAQ==',
    };
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    final root = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('nova-remote-picker-');
      final paths = <String, String>{};
      for (final row in samples.entries) {
        final path = '${root.path}/${row.key}';
        await File(path).writeAsBytes(base64Decode(row.value));
        paths[row.key] = path;
      }
      await box.put('sticker_local_cache', paths);
      for (final ref in paths.keys) {
        await NChatRemoteSticker.preload('tg:$ref');
      }
      return root;
    }))!;
    addTearDown(() async {
      await box.close();
      await root.delete(recursive: true);
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (final name in samples.keys) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NChatRemoteSticker(
        reference: 'tg:$name', size: 72, animate: false, formatHint: 'video',
      ))));
      await tester.pump();
      final image = find.descendant(of: find.byType(NChatRemoteSticker), matching: find.byType(Image));
      expect(tester.widget<Image>(image).fit, BoxFit.contain);
      final provider = tester.widget<Image>(image).image;
      final stream = provider.resolve(ImageConfiguration.empty);
      expect(stream.completer, isA<OneFrameImageStreamCompleter>());
      final raw = find.descendant(of: image, matching: find.byType(RawImage));
      for (var i = 0; i < 20 && tester.widget<RawImage>(raw).image == null; i++) {
        await tester.runAsync(() => File('${root.path}/$name').readAsBytes());
        await tester.pump();
      }
      final raster = tester.widget<RawImage>(raw).image!;
      expect((raster.width, raster.height), (8, 4));
      final pixels = (await tester.runAsync(() => raster.toByteData()))!;
      expect(pixels.getUint8(3), 0);
      expect(pixels.getUint8((8 + 1) * 4 + 3), 255);
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.widget<RawImage>(raw).image, same(raster));
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Lite requires a tap; background, reduced motion and hidden rows cannot play', (tester) async {
    final detector = VisibilityDetectorController.instance;
    final previousInterval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    final settings = NChatSettings.instance..attach(box, null);
    await settings.update({'performanceMode': 'lite', 'animateStickers': true});
    final root = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('nova-remote-animation-');
      final bytes = utf8.encode('{"v":"5.7.4","fr":24,"ip":0,"op":24,"w":64,"h":64,"layers":[]}');
      final path = '${root.path}/local.tgs';
      await File(path).writeAsBytes(gzip.encode(bytes));
      await box.put('sticker_local_cache', {'animation': path});
      await StickerCacheService.instance.fetch('tg:animation');
      return root;
    }))!;
    addTearDown(() async {
      detector.updateInterval = previousInterval;
      settings.detach();
      await box.close();
      await root.delete(recursive: true);
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget view({bool reduced = false, bool animate = true}) => NChatPerformanceScope(
      child: MaterialApp(home: Scaffold(body: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: SizedBox(height: 128, child: SingleChildScrollView(
          controller: controller,
          child: Column(children: [
            NChatRemoteSticker(reference: 'tg:animation', formatHint: 'static', size: 96, animate: animate),
            const SizedBox(height: 400),
          ]),
        )),
      ))),
    );
    bool? playing() => tester.widget<LottieBuilder>(find.byType(LottieBuilder)).animate;
    await tester.pumpWidget(view());
    for (var i = 0; i < 5 && find.byType(LottieBuilder).evaluate().isEmpty; i++) {
      await tester.pump();
    }
    expect(playing(), isFalse);
    await tester.tap(find.byType(NChatRemoteSticker));
    await tester.pump();
    expect(playing(), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(playing(), isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(playing(), isFalse);
    await settings.update({'performanceMode': 'balanced'});
    await tester.pump();
    expect(playing(), isTrue);
    controller.jumpTo(180);
    await tester.pump();
    await tester.pump();
    expect(playing(), isFalse);
    controller.jumpTo(0);
    await tester.pump();
    await tester.pump();
    expect(playing(), isTrue);
    await tester.pumpWidget(view(reduced: true));
    expect(playing(), isFalse);
    await tester.pumpWidget(view(animate: false));
    expect(playing(), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
