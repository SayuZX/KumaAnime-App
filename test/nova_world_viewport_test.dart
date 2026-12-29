import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/game/game.dart';
import 'package:kumaanime/features/nova_world/nova_world.dart';
import 'package:kumaanime/features/player/services/pip_orientation_service.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('kumaanime.app/nova_world_window');
const _landscape = [
  'DeviceOrientation.landscapeLeft',
  'DeviceOrientation.landscapeRight',
];
const _portrait = ['DeviceOrientation.portraitUp'];

// Model the host window at the platform boundary, not an orientation preference
// guessed from the physical size of the test view.
class _Window {
  List<String> orientation = _portrait;
  String mode = 'SystemUiMode.edgeToEdge';
  bool hidden = false;
  bool failEnter = false;
  int entries = 0;
  int restores = 0;
  int captured = 0;
  int sdk = 34;
  bool raw = false;
  Completer<void>? waiting;
  List<String>? overlays;
  Map<String, Object?>? restored;

  Future<Object?> native(MethodCall call) async {
    switch (call.method) {
      case 'capture':
        captured++;
        return {
          'orientations': orientation.map((o) => o.split('.').last).toList(),
          'immersive': hidden,
          'top': !hidden,
          'bottom': !hidden,
          'requestedOrientation': raw ? 14 : 1,
          'useRawOrientation': raw,
          'layoutInDisplayCutoutMode': 2,
          'sdkInt': sdk,
        };
      case 'enter':
        if (failEnter) throw PlatformException(code: 'no_window');
        hidden = true;
        entries++;
      case 'restore':
        restores++;
        restored = Map<String, Object?>.from(call.arguments as Map);
        hidden = restored!['immersive'] == true;
        if (restored!['useRawOrientation'] == true) orientation = _portrait;
    }
    return null;
  }

  Future<Object?> system(MethodCall call) async {
    switch (call.method) {
      case 'SystemChrome.setPreferredOrientations':
        orientation = List<String>.from(call.arguments as List);
        if (orientation.length == 2 && waiting != null) await waiting!.future;
      case 'SystemChrome.setEnabledSystemUIMode':
        mode = call.arguments as String;
        hidden = mode == 'SystemUiMode.immersiveSticky';
      case 'SystemChrome.setEnabledSystemUIOverlays':
        overlays = List<String>.from(call.arguments as List);
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Window window;
  setUp(() {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    window = _Window();
    messenger.setMockMethodCallHandler(_channel, window.native);
    messenger.setMockMethodCallHandler(SystemChannels.platform, window.system);
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets(
    'home → game → back restores the same policy on repeated entries and while covered',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final foreground = <bool>[];
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Text('Nova')),
      );
      final nav = navigator.currentState!;
      for (var i = 0; i < 3; i++) {
        unawaited(
          nav.push<void>(
            MaterialPageRoute(
              builder: (_) => GameViewport(
                onForeground: foreground.add,
                child: const WorldFrame(child: Text('Padang Luma')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(window.orientation, _landscape);
        expect(window.mode, 'SystemUiMode.immersiveSticky');
        expect(window.hidden, isTrue);
        expect(foreground.last, isTrue);
        unawaited(
          nav.push<void>(
            MaterialPageRoute(builder: (_) => const Text('Other route')),
          ),
        );
        await tester.pumpAndSettle();
        expect(window.orientation, _portrait);
        expect(window.hidden, isFalse);
        expect(foreground.last, isFalse);
        nav.pop();
        await tester.pumpAndSettle();
        expect(window.orientation, _landscape);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Nova'), findsOneWidget);
        expect(window.orientation, _portrait);
        expect(window.mode, 'SystemUiMode.edgeToEdge');
        expect(window.restored!['layoutInDisplayCutoutMode'], 2);
        expect(window.hidden, isFalse);
      }
      expect(window.captured, window.restores);
    },
  );

  testWidgets(
    'minimize, host edge-to-edge, resume, failed initialization and retry',
    (tester) async {
      final states = <bool>[];
      Widget app(bool active) => MaterialApp(
        home: GameViewport(
          active: active,
          onForeground: states.add,
          child: const SizedBox.expand(),
        ),
      );
      await tester.pumpWidget(app(true));
      await tester.pump();
      for (final transition in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(transition);
        await tester.pump();
      }
      expect(states.last, isFalse);
      expect(window.restores, 0);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(states.last, isTrue);
      expect(window.entries, 2);
      expect(window.hidden, isTrue);
      expect(window.captured, 1);
      await tester.pumpWidget(app(false));
      await tester.pump();
      expect(window.orientation, _portrait);
      expect(window.hidden, isFalse);
      await tester.pumpWidget(app(true));
      await tester.pump();
      expect(window.orientation, _landscape);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(window.orientation, _portrait);
      expect(window.restores, 2);
    },
  );

  testWidgets(
    'native setup failure rolls back even after orientation succeeded',
    (tester) async {
      window.failEnter = true;
      var failed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: GameViewport(
            onWindowFailure: () => failed = true,
            child: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      expect(failed, isTrue);
      expect(window.restores, 1);
      expect(window.hidden, isFalse);
      expect(window.orientation, _portrait);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(window.restores, 1);
    },
  );

  testWidgets(
    'disposing mid-rotation cannot apply stale immersive or restore over the next owner',
    (tester) async {
      window.waiting = Completer<void>();
      final first = GameLifecycleService();
      final pending = first.enter();
      await tester.pump();
      expect(window.orientation, _landscape);
      first.dispose();
      final second = GameLifecycleService();
      final next = second.enter();
      window.waiting!.complete();
      await tester.pump();
      expect(await pending, isFalse);
      expect(await next, isTrue);
      expect(window.entries, 1);
      expect(window.restores, 0);
      expect(window.captured, 1);
      second.dispose();
      await tester.pump();
      expect(window.orientation, _portrait);
      expect(window.hidden, isFalse);
    },
  );

  testWidgets(
    'immersive mode returns after IME closure only while Nova World owns the window',
    (tester) async {
      final game = GameLifecycleService();
      await game.enter();
      game.keyboardChanged(true);
      game.keyboardChanged(false);
      await tester.pump(const Duration(milliseconds: 1101));
      expect(window.entries, 2);
      game.keyboardChanged(false);
      game.dispose();
      await tester.pump(const Duration(seconds: 2));
      expect(window.entries, 2);
      expect(window.hidden, isFalse);
    },
  );

  testWidgets(
    'full canvas with inset-aware overlays survives wide phones, tablets and portrait-locked hosts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const surface = Key('surface');
      EdgeInsets? safe;
      for (final size in [
        const Size(640, 320),
        const Size(844, 390),
        const Size(1366, 768),
        const Size(1024, 768),
        const Size(375, 812),
      ]) {
        tester.view.physicalSize = size;
        final portrait = size.width < size.height;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                viewPadding: const EdgeInsets.only(bottom: 17),
                systemGestureInsets: const EdgeInsets.only(right: 12),
                displayFeatures: [
                  DisplayFeature(
                    bounds: portrait
                        ? const Rect.fromLTWH(100, 2, 60, 30)
                        : const Rect.fromLTWH(4, 100, 28, 40),
                    type: DisplayFeatureType.cutout,
                    state: DisplayFeatureState.unknown,
                  ),
                ],
              ),
              child: GameViewport(
                onInsets: (value) => safe = value,
                child: const WorldFrame(child: SizedBox.expand(key: surface)),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.getSize(find.byKey(surface)),
          portrait ? Size(size.height, size.width) : size,
        );
        expect(safe!.left, 32);
        expect(safe!.right, portrait ? 17 : 12);
        expect(safe!.bottom, portrait ? 0 : 17);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(window.orientation, _portrait);
    },
  );

  test('iOS restores the captured orientation mask and does not invoke Android window controls', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final previous = ['DeviceOrientation.portraitUp', ..._landscape];
    window.orientation = previous;
    final game = GameLifecycleService();
    expect(await game.enter(), isTrue);
    expect(window.orientation, _landscape);
    expect(window.mode, 'SystemUiMode.immersiveSticky');
    await game.leave();
    expect(window.mode, 'SystemUiMode.edgeToEdge');
    expect(window.orientation, previous);
    expect(window.entries, 0);
    expect(window.restores, 0);
  });

  test('returning to an immersive video preserves player policy and its own exit behavior', () async {
    final player = PipOrientationService();
    await player.applyViewportMode(
      fullscreen: true,
      portraitShellAllowed: false,
    );
    final game = GameLifecycleService();
    await game.enter();
    await game.leave();
    expect(player.isFullscreen, isTrue);
    expect(window.orientation, _landscape);
    expect(window.hidden, isTrue);
    await player.applyViewportMode(
      fullscreen: false,
      portraitShellAllowed: true,
    );
    expect(window.orientation, _portrait);
    expect(window.hidden, isFalse);
    await player.restoreOnExit();
    expect(window.orientation, ['DeviceOrientation.portraitUp', ..._landscape]);
  });

  test(
    'raw Android orientation policy and pre-29 visible bars are restored',
    () async {
      window.raw = true;
      window.sdk = 28;
      final game = GameLifecycleService();
      await game.enter();
      await game.leave();
      expect(window.restored!['requestedOrientation'], 14);
      expect(window.overlays, [
        'SystemUiOverlay.top',
        'SystemUiOverlay.bottom',
      ]);
      expect(window.orientation, _portrait);
    },
  );
}
