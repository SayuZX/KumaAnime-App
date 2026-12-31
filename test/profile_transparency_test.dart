import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/services/decoration_cache.dart';
import 'package:kumaanime/features/avatar_decoration/widgets/presence_indicator.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_frame.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_avatar_decoration.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_layer.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(GlobalKey capture, Widget child) => MaterialApp(
  theme: AppTheme.build(appTheme),
  home: Center(
    child: RepaintBoundary(key: capture, child: child),
  ),
);

Future<Uint8List> _capture(WidgetTester tester, GlobalKey key) async =>
    (await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      try {
        return (await image.toByteData())!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

Future<void> _decode(WidgetTester tester) async {
  final images = find.byType(Image);
  await tester.runAsync(() async {
    for (final element in images.evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.runAsync(
    () => ui.FragmentProgram.fromAsset('shaders/nova_profile_alpha.frag'),
  );
  await tester.pumpAndSettle();
}

List<int> _rgba(Uint8List data, int width, int x, int y) {
  final offset = (y * width + x) * 4;
  return data.sublist(offset, offset + 4);
}

void main() {
  setUp(() {
    appTheme = AppColors.dark;
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
  });

  testWidgets(
    'profile header and picker leave gaps around the photo clear and the bunny untinted',
    (tester) async {
      await tester.runAsync(DecorationCache.instance.load);
      final key = GlobalKey();
      await tester.pumpWidget(
        _host(key, const NovaAvatarDecoration(size: 120, animated: false)),
      );
      await _decode(tester);
      final photo = await _capture(tester, key);
      for (final id in ['cat', 'rain', 'fire', 'bubble', 'prisma']) {
        await tester.pumpWidget(
          _host(
            key,
            NovaProfileAvatar(
              label: 'Portrait',
              child: NovaAvatarDecoration(
                size: 144,
                decorationId: id,
                animated: false,
                ring: Colors.red,
              ),
            ),
          ),
        );
        await _decode(tester);
        final art = await _capture(tester, key);
        final size = tester.getSize(find.byKey(key)).width.round();
        final mid = size ~/ 2;
        expect(_rgba(art, size, 0, 0).last, 0);
        if (id == 'cat') {
          expect(_rgba(art, size, mid, 6).last, 0);
          expect(_rgba(art, size, mid, mid + 58), _rgba(photo, 120, 60, 118));
          // The ear extends outside the circular crop; it must remain painted.
          expect(_rgba(art, size, mid - 53, mid - 53).last, greaterThan(0));
        }
        for (final (dx, dy) in [(0, 0), (-12, -19), (18, -21), (25, 9)]) {
          expect(
            _rgba(art, size, mid + dx, mid + dy),
            _rgba(photo, 120, 60 + dx, 60 + dy),
            reason: id,
          );
        }
      }
    },
  );

  testWidgets(
    'a transparent entrance crosses avatar and status without tracking the scroll',
    (tester) async {
      final key = GlobalKey();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      const overlay = Column(
        children: [
          SizedBox(height: 100),
          Expanded(
            child: ColoredBox(
              color: Color(0x806000D0),
              child: SizedBox.expand(),
            ),
          ),
        ],
      );
      Widget page(Widget? foreground) => _host(
        key,
        SizedBox.square(
          dimension: 180,
          child: NovaProfileEffectLayer(
            effect: foreground,
            child: SingleChildScrollView(
              controller: scroll,
              child: const Column(
                children: [
                  SizedBox(height: 82),
                  NovaAvatarDecoration(
                    size: 88,
                    showPresence: true,
                    isOnline: true,
                    animated: false,
                  ),
                  SizedBox(height: 180),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(page(null));
      await _decode(tester);
      final original = await _capture(tester, key);
      final dot =
          tester.getCenter(find.byType(PresenceIndicator)) -
          tester.getTopLeft(find.byKey(key));
      final status = _rgba(original, 180, dot.dx.floor(), dot.dy.floor());
      final face = _rgba(original, 180, 90, 126);
      expect(face.last, 255);
      expect(status.last, 255);
      await tester.pumpWidget(page(overlay));
      await _decode(tester);
      final before = await _capture(tester, key);
      expect(_rgba(before, 180, 90, 126), isNot(face));
      expect(_rgba(before, 180, dot.dx.floor(), dot.dy.floor()), isNot(status));
      scroll.jumpTo(70);
      await tester.pump();
      final after = await _capture(tester, key);
      expect(_rgba(after, 180, 90, 56), face);
      expect(_rgba(after, 180, dot.dx.floor(), dot.dy.floor() - 70), status);
      expect(_rgba(after, 180, 90, 126).last, 128);
    },
  );

  testWidgets(
    'nameplate keeps artwork proportions on the right and fades away from the name',
    (tester) async {
      final key = GlobalKey();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFF2C94A3), BlendMode.src);
      final picture = recorder.endRecording();
      final source = (await tester.runAsync(() => picture.toImage(128, 32)))!;
      picture.dispose();
      addTearDown(source.dispose);
      await tester.pumpWidget(
        _host(
          key,
          SizedBox(
            width: 240,
            height: 40,
            child: CosmeticFrame(image: source, avatar: false, nameplate: true),
          ),
        ),
      );
      await _decode(tester);
      final pixels = await _capture(tester, key);
      expect(_rgba(pixels, 240, 79, 20).last, 0);
      expect(_rgba(pixels, 240, 90, 20).last, lessThan(3));
      expect(_rgba(pixels, 240, 160, 20).last, inInclusiveRange(70, 100));
      expect(_rgba(pixels, 240, 238, 20).last, inInclusiveRange(180, 185));
    },
  );

  testWidgets(
    'V3.1 matte correction keeps bright foreground and transparent negative space',
    (tester) async {
      final key = GlobalKey();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(const Color(0xC0151F2A), BlendMode.src);
      canvas.drawCircle(
        const Offset(45, 55),
        9,
        Paint()..color = const Color(0xFFFFFFFF),
      );
      for (final x in [0.0, 85.0]) {
        canvas.drawRect(
          Rect.fromLTWH(x, 26, 5, 8),
          Paint()..color = const Color(0xFF0EE4B6),
        );
      }
      final picture = recorder.endRecording();
      final source = (await tester.runAsync(() => picture.toImage(90, 120)))!;
      picture.dispose();
      addTearDown(source.dispose);
      await tester.pumpWidget(
        _host(
          key,
          SizedBox(
            width: 90,
            height: 120,
            child: CosmeticFrame(image: source, avatar: false),
          ),
        ),
      );
      await _decode(tester);
      final image = await _capture(tester, key);
      expect(_rgba(image, 90, 45, 55), [255, 255, 255, 255]);
      expect(_rgba(image, 90, 3, 55).last, 0);
      expect(_rgba(image, 90, 45, 16).last, 0);
      expect(_rgba(image, 90, 45, 30).last, 0);
      expect(_rgba(image, 90, 2, 30), [14, 228, 182, 255]);
    },
  );

  testWidgets(
    'legacy glow has no fill or clipping and leaves clear photo pixels clear',
    (tester) async {
      final key = GlobalKey();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawCircle(
        const Offset(32, 32),
        13,
        Paint()..color = const Color(0xFFFFCC00),
      );
      final picture = recorder.endRecording();
      final url = await tester.runAsync(() async {
        final source = await picture.toImage(64, 64);
        final bytes = (await source.toByteData(
          format: ui.ImageByteFormat.png,
        ))!;
        source.dispose();
        return 'data:image/png;base64,${base64Encode(bytes.buffer.asUint8List())}';
      });
      picture.dispose();
      await tester.pumpWidget(
        _host(
          key,
          FluentAvatar(
            avatar: url!,
            name: '',
            decorationId: 'glow',
            inChat: true,
            size: 110,
          ),
        ),
      );
      await _decode(tester);
      final pixels = await _capture(tester, key);
      expect(_rgba(pixels, 110, 55, 55), [255, 204, 0, 255]);
      expect(_rgba(pixels, 110, 55, 35).last, 0);
      expect(_rgba(pixels, 110, 55, 19).last, greaterThan(0));
      expect(_rgba(pixels, 110, 0, 0).last, 0);
    },
  );
}
