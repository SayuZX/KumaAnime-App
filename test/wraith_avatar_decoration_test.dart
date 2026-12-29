import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/profile/wraithAvatarDecoration.dart';

Widget _host(Widget child, {bool reducedMotion = false, bool ticking = true}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reducedMotion),
        child: TickerMode(
          enabled: ticking,
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );

Future<void> _loadArtwork(WidgetTester tester) async {
  final finder = find.byKey(const ValueKey('wraith-artwork'));
  final image = tester.widget<Image>(finder);
  await tester
      .runAsync(() => precacheImage(image.image, tester.element(finder)));
  await tester.pump();
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
  });

  test('legacy wraith survives caching but not client profile writes', () {
    final profile = UserProfile(avatarDecorationId: 'wraith');
    expect(profile.copy().avatarDecorationId, 'wraith');
    expect(profile.toEditableMap(), isNot(contains('avatarDecorationId')));
    profile.decorations = [];
    expect(profile.avatarDecorationId, 'none');
  });

  testWidgets(
      'decorated avatar remains tappable and stops scheduling after disposal',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(GestureDetector(
      onTap: () => taps++,
      child: const FluentAvatar(
          avatar: '', name: 'Nova', size: 84, decorationId: 'wraith'),
    )));
    await _loadArtwork(tester);
    await tester.tap(find.text('N'));
    expect(taps, 1);
    await tester.pump(const Duration(milliseconds: 2500));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('reduced motion holds a static decoration and can resume',
      (tester) async {
    const avatar = FluentAvatar(
        avatar: '', name: 'Nova', size: 84, decorationId: 'wraith');
    await tester.pumpWidget(_host(avatar, reducedMotion: true));
    await _loadArtwork(tester);
    expect(find.byKey(const ValueKey('wraith-artwork')), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(_host(avatar));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(_host(avatar, ticking: false));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'only skulls and energy move, then settle after one three-second cycle',
      (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(_host(RepaintBoundary(
      key: key,
      child: const SizedBox.square(
        dimension: 240,
        child: Center(
          child: WraithAvatarDecoration(
            size: 144,
            child: DecoratedBox(
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: Color(0xFF222633)),
            ),
          ),
        ),
      ),
    )));
    await _loadArtwork(tester);
    Future<Uint8List> fixedFramePixels() async {
      final frame = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('wraith-stationary-frame')));
      final image = await frame.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }

    final frameBefore = await tester.runAsync(fixedFramePixels);
    Future<Uint8List> pixels() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    }

    final before = await tester.runAsync(pixels);
    await tester.pump(const Duration(milliseconds: 2300));
    final moving = await tester.runAsync(pixels);
    expect(listEquals(before, moving), false);
    expect(
        listEquals(frameBefore, await tester.runAsync(fixedFramePixels)), true);
    await tester.pump(
        WraithAvatarDecoration.cycle - const Duration(milliseconds: 2300));
    await tester.pump(const Duration(milliseconds: 1));
    final settled = await tester.runAsync(pixels);
    expect(listEquals(before, settled), true);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(milliseconds: 750));
    expect(listEquals(settled, await tester.runAsync(pixels)), true);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  if (const bool.fromEnvironment('PROFILE_EFFECT_PREVIEW')) {
    testWidgets('export one complete preview loop', (tester) async {
      await tester.binding.setSurfaceSize(const Size(480, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        await (FontLoader('Inter')
              ..addFont(rootBundle.load('lib/assets/fonts/Inter-Regular.ttf')))
            .load();
      });
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            backgroundColor: const Color(0xFF202127),
            body: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  const SizedBox(height: 42),
                  const Text('NOVA / AVATAR DECORATIONS',
                      style: TextStyle(
                          color: Color(0xFF9598A5),
                          fontSize: 12,
                          letterSpacing: 2)),
                  const SizedBox(height: 70),
                  WraithAvatarDecoration(
                    size: 210,
                    child: Container(
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: Alignment(-0.35, -0.5),
                          colors: [Color(0xFF515463), Color(0xFF272932)],
                        ),
                      ),
                      child: const Text('N',
                          style: TextStyle(
                              color: Color(0xFFACADBA),
                              fontSize: 70,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(height: 74),
                  const Text('Nova Wraith',
                      style: TextStyle(color: Color(0xFFF2F2F5), fontSize: 25)),
                  const SizedBox(height: 10),
                  const Text('Violet glow • animated skulls • soul sparks',
                      style: TextStyle(color: Color(0xFF9598A5), fontSize: 13)),
                ],
              ),
            ),
          ),
        ),
      ));
      await _loadArtwork(tester);
      final folder =
          Directory('output/profile-effects/kuma-wraith-effects/frames');
      await tester.runAsync(() => folder.create(recursive: true));
      final frames = WraithAvatarDecoration.cycle.inMilliseconds ~/ 50;
      for (var i = 0; i < frames; i++) {
        if (i > 0) await tester.pump(const Duration(milliseconds: 50));
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
                  '${folder.path}/wraith-${i.toString().padLeft(3, '0')}.png')
              .writeAsBytes(png!.buffer.asUint8List());
        });
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
