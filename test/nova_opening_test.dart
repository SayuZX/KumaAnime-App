import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/theme/nova_palette.dart';
import 'package:kumaanime/core/ui/ui.dart' show AppColors;
import 'package:kumaanime/features/startup/startup.dart';
import 'package:kumaanime/features/startup/controllers/startup_tasks.dart';
import 'package:xml/xml.dart';

Future<void> advance(
  WidgetTester tester,
  int milliseconds, {
  int hz = 60,
}) async {
  final end = milliseconds * 1000;
  var elapsed = 0;
  for (var frame = 1; elapsed < end; frame++) {
    final next = (frame * 1000000 / hz).round().clamp(0, end);
    await tester.pump(Duration(microseconds: next - elapsed));
    elapsed = next;
  }
}

double pageScale(WidgetTester tester) =>
    tester.widget<ScaleTransition>(find.byType(ScaleTransition)).scale.value;

int _rgba(Color color) => ((color.toARGB32() << 8) | 255) & 0xffffffff;

Future<List<int>> _pixels(
  WidgetTester tester,
  GlobalKey boundary,
  List<Offset> points,
) async {
  final layer =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await layer.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      return [
        for (final p in points)
          bytes.getUint32(
            ((image.height ~/ 2 + p.dy.round()) * image.width +
                    image.width ~/ 2 +
                    p.dx.round()) *
                4,
          ),
      ];
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  for (final hz in [60, 90, 120]) {
    testWidgets('one page, exact beat and dive at $hz Hz, no early taps', (
      tester,
    ) async {
      var builds = 0;
      var taps = 0;
      final page = Builder(
        builder: (_) {
          builds++;
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => taps++,
          );
        },
      );
      await tester.pumpWidget(NovaOpening(ready: true, child: page));
      await tester.pump();
      await advance(tester, 620, hz: hz);
      expect(pageScale(tester), closeTo(1.14, .00001));
      await advance(tester, 60, hz: hz);
      expect(pageScale(tester), closeTo(1.14, .00001));
      await advance(tester, 450, hz: hz);
      // Half of the 900 ms cubic dive is only 11.9% of the way through.
      expect(pageScale(tester), closeTo(1.1086, .0005));
      await tester.tapAt(const Offset(160, 200));
      expect(taps, 0);
      await advance(tester, 449, hz: hz);
      expect(find.byType(AbsorbPointer), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(pageScale(tester), 1);
      expect(find.byType(AbsorbPointer), findsNothing);
      expect(builds, 1);
      await tester.tapAt(const Offset(160, 200));
      expect(taps, 1);
      await tester.pumpWidget(NovaOpening(ready: true, child: page));
      expect(pageScale(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets(
    'unknown motion preference and slow init idle; a 2s frame counts as 25ms',
    (tester) async {
      Widget launch({bool prefs = true, bool ready = false}) => NovaOpening(
        ready: ready,
        preferencesReady: prefs,
        child: const SizedBox.expand(),
      );
      await tester.pumpWidget(launch(prefs: false));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(launch());
      await advance(tester, 680);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(AbsorbPointer), findsOneWidget);
      await tester.pumpWidget(launch(ready: true));
      await tester.pump();
      await advance(tester, 425);
      final before = pageScale(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(pageScale(tester), lessThan(before));
      expect(pageScale(tester), closeTo(1.1086, .0005));
      await advance(tester, 450);
      expect(pageScale(tester), 1);
      expect(find.byType(AbsorbPointer), findsNothing);
    },
  );

  testWidgets('system and saved reduced motion wait only for initialization', (
    tester,
  ) async {
    for (final system in [true, false]) {
      Widget app(bool ready, bool reduce) => MediaQuery(
        data: MediaQueryData(disableAnimations: system),
        child: NovaOpening(
          ready: ready,
          reduceMotion: reduce,
          child: const SizedBox.expand(),
        ),
      );
      await tester.pumpWidget(app(false, false));
      await advance(tester, 120);
      await tester.pumpWidget(app(false, !system));
      await tester.pump();
      expect(find.byType(AbsorbPointer), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(app(true, !system));
      expect(find.byType(AbsorbPointer), findsNothing);
      expect(pageScale(tester), 1);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('warm launch and a motion change during dive skip permanently', (
    tester,
  ) async {
    Widget launch(bool skip) => NovaOpening(
      ready: true,
      reduceMotion: skip,
      child: const SizedBox.expand(),
    );
    await tester.pumpWidget(launch(true));
    expect(find.byType(AbsorbPointer), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(launch(false));
    await advance(tester, 1200);
    expect(pageScale(tester), greaterThan(1));
    await tester.pumpWidget(launch(true));
    expect(pageScale(tester), 1);
    await tester.pumpWidget(launch(false));
    expect(find.byType(AbsorbPointer), findsNothing);
  });

  for (final ready in [false, true]) {
    testWidgets(
      'backgrounding with ready=$ready never replays or reveals early',
      (tester) async {
        final lifecycle = tester.binding.handleAppLifecycleStateChanged;
        lifecycle(AppLifecycleState.resumed);
        await tester.pumpWidget(
          NovaOpening(ready: ready, child: const SizedBox.expand()),
        );
        await advance(tester, ready ? 1100 : 200);
        lifecycle(AppLifecycleState.inactive);
        await tester.pump();
        expect(find.byType(AbsorbPointer), findsOneWidget);
        lifecycle(AppLifecycleState.hidden);
        lifecycle(AppLifecycleState.paused);
        lifecycle(AppLifecycleState.hidden);
        lifecycle(AppLifecycleState.inactive);
        lifecycle(AppLifecycleState.resumed);
        await tester.pump();
        expect(
          find.byType(AbsorbPointer),
          ready ? findsNothing : findsOneWidget,
        );
        await tester.pumpWidget(
          const NovaOpening(ready: true, child: SizedBox.expand()),
        );
        expect(pageScale(tester), 1);
        expect(find.byType(AbsorbPointer), findsNothing);
      },
    );
  }

  testWidgets(
    'first raster matches the native Android and iOS logo without a decode frame',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size.square(288);
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: const MediaQuery(
            data: MediaQueryData(platformBrightness: Brightness.light),
            child: NovaOpening(
              ready: false,
              preferencesReady: false,
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      final samples = [
        for (var y = -90; y <= 90; y += 4)
          for (var x = -90; x <= 90; x += 4) Offset(x.toDouble(), y.toDouble()),
      ];
      final firstFrame = await _pixels(tester, boundary, samples);
      final background = _rgba(NovaPalette.light.background);
      const res = 'android/app/src/main/res';
      final assets = {
        '$res/drawable-mdpi/splash.png',
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage.png',
      };
      for (final folder in ['values-v31', 'values-night-v31']) {
        final styles = XmlDocument.parse(
          File('$res/$folder/styles.xml').readAsStringSync(),
        );
        final icon = styles
            .findAllElements('item')
            .singleWhere(
              (item) =>
                  item.getAttribute('name') ==
                  'android:windowSplashScreenAnimatedIcon',
            )
            .innerText
            .trim();
        assets.add('$res/drawable-mdpi/${icon.split('/').last}.png');
      }
      for (final asset in assets) {
        final difference = await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(
            await File(asset).readAsBytes(),
          );
          final image = (await codec.getNextFrame()).image;
          codec.dispose();
          try {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            var error = 0.0;
            for (var i = 0; i < samples.length; i++) {
              final x = image.width ~/ 2 + samples[i].dx.toInt();
              final y = image.height ~/ 2 + samples[i].dy.toInt();
              final pixel = bytes.getUint32((y * image.width + x) * 4);
              final uncovered = 1 - (pixel & 255) / 255;
              for (final shift in const [8, 16, 24]) {
                final native =
                    ((pixel >> shift) & 255) +
                    ((background >> shift) & 255) * uncovered;
                error += (native - ((firstFrame[i] >> shift) & 255)).abs();
              }
            }
            return error / (3 * samples.length);
          } finally {
            image.dispose();
          }
        });
        // Native PNG sampling and vector antialiasing differ near contours.
        expect(difference, lessThan(4), reason: asset);
      }
    },
  );

  for (final (size, brightness, target) in [
    (const Size(375, 812), Brightness.light, NovaPalette.dark.background),
    (const Size(812, 375), Brightness.dark, NovaPalette.light.background),
    (const Size(1024, 850), Brightness.dark, NovaPalette.amoled.background),
  ]) {
    testWidgets('Nova disc, glint, ribbon cutout and themed release at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final boundary = GlobalKey();
      const pageColor = Color(0xff17a558);
      final page = _rgba(pageColor);
      final field = _rgba(target);
      final native = _rgba(
        brightness == Brightness.dark
            ? NovaPalette.dark.background
            : NovaPalette.light.background,
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MediaQuery(
            data: MediaQueryData(
              size: size,
              platformBrightness: brightness,
              textScaler: TextScaler.linear(3),
            ),
            child: NovaOpening(
              ready: true,
              background: target,
              child: const ColoredBox(color: pageColor),
            ),
          ),
        ),
      );
      await tester.pump();
      final corner = Offset(size.width / 2 - 2, 2 - size.height / 2);
      final initial = await _pixels(tester, boundary, [
        corner,
        Offset.zero,
        const Offset(79, 0),
        const Offset(82, 0),
      ]);
      expect(initial.first, native);
      expect(initial[2], isNot(native));
      expect(initial.last, native);
      await advance(tester, 120);
      final glint = await _pixels(tester, boundary, [corner, Offset.zero]);
      expect(glint.first, isNot(anyOf(native, field)));
      expect((glint.last >> 8) & 255, lessThan(((initial[1] >> 8) & 255) - 10));
      await advance(tester, 500);
      final settled = await _pixels(tester, boundary, [
        corner,
        const Offset(82, 0),
      ]);
      expect(settled.first, field);
      expect(settled.last, isNot(field));
      await advance(tester, 580);
      final partial = await _pixels(tester, boundary, [corner, Offset.zero]);
      expect(partial.first, field);
      expect(partial.last, isNot(anyOf(field, page, initial[1])));
      expect(partial.last & 255, 255, reason: 'the cutout must not erase Home');
      await advance(tester, 120);
      final open = await _pixels(tester, boundary, [
        corner,
        Offset.zero,
        const Offset(-47, 0),
        const Offset(0, -50),
      ]);
      expect(open.first, field);
      expect(open[1], page);
      expect(open[2], page);
      expect(open.last, isNot(page));
      await advance(tester, 235);
      final fading = await _pixels(tester, boundary, [corner, Offset.zero]);
      expect(fading.first, isNot(anyOf(field, page)));
      expect(fading.last, page);
      await advance(tester, 25);
      expect(await _pixels(tester, boundary, [corner, Offset.zero]), [
        page,
        page,
      ]);
    });
  }

  testWidgets('system theme and semantics follow the visible launch surface', (
    tester,
  ) async {
    final boundary = GlobalKey();
    var prompts = 0;
    Widget launch(Brightness brightness, bool ready) => RepaintBoundary(
      key: boundary,
      child: MediaQuery(
        data: MediaQueryData(platformBrightness: brightness),
        child: NovaOpening(
          ready: ready,
          onRevealed: () => prompts++,
          child: Semantics(
            container: true,
            label: 'Home',
            textDirection: TextDirection.ltr,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpWidget(launch(Brightness.light, false));
    await advance(tester, 700);
    expect(find.bySemanticsLabel('Nova'), findsOneWidget);
    expect(find.bySemanticsLabel('Home'), findsNothing);
    expect(prompts, 0);
    await tester.pumpWidget(launch(Brightness.dark, true));
    expect(await _pixels(tester, boundary, [const Offset(120, 0)]), [
      _rgba(NovaPalette.dark.background),
    ]);
    await advance(tester, 900);
    expect(find.bySemanticsLabel('Nova'), findsNothing);
    expect(find.bySemanticsLabel('Home'), findsOneWidget);
    await tester.pumpWidget(launch(Brightness.light, true));
    expect(prompts, 1);
  });

  testWidgets('failed verification has its own localized route before the app exists', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(StartupFailure(
      colors: AppColors.dark,
      locale: const Locale('id'),
      timedOut: false,
      verificationFailed: true,
      retrying: false,
      onRetry: () => attempts++,
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('tidak dapat memverifikasi'), findsOneWidget);
    await tester.tap(find.text('Coba Lagi'));
    expect(attempts, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a slow optional service cannot block the opening or a sibling service', (tester) async {
    final slow = Completer<void>();
    var opened = false;
    final result = startService('slow', () => slow.future, timeout: const Duration(seconds: 2));
    final sibling = startService('other', () => opened = true);
    await tester.pumpWidget(const NovaOpening(ready: true, child: SizedBox.expand()));
    await tester.pump();
    await advance(tester, 1600);
    expect(find.byType(AbsorbPointer), findsNothing);
    expect(opened && await sibling, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(await result, isFalse);
    slow.complete();
    await tester.pump();
    expect(await startService('retry', () => Future<void>.value()), isTrue);
  });

  testWidgets(
    'localized startup error keeps retry available without duplicate requests',
    (tester) async {
      var attempts = 0;
      Widget error(bool busy) => StartupFailure(
        colors: AppColors.amoled,
        locale: const Locale('id'),
        timedOut: true,
        retrying: busy,
        onRetry: () => attempts++,
      );
      await tester.pumpWidget(error(false));
      await tester.pumpAndSettle();
      expect(
        find.text('Nova terlalu lama dimuat. Silakan coba lagi.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Coba Lagi'));
      expect(attempts, 1);
      await tester.pumpWidget(error(true));
      await tester.tapAt(tester.getCenter(find.text('Coba Lagi')));
      expect(attempts, 1);
      await tester.pumpWidget(error(false));
      await tester.tap(find.text('Coba Lagi'));
      expect(attempts, 2);
    },
  );
}
