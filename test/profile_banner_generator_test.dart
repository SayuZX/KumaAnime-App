import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/music/services/artwork_palette_service.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/profile/nova_banner_generator.dart';
import 'package:material_ui/material_ui.dart';

Future<Uint8List> _pixels(WidgetTester tester, GlobalKey key) async =>
    (await tester.runAsync(() async {
      final image = await tester
          .renderObject<RenderRepaintBoundary>(find.byKey(key))
          .toImage();
      try {
        return (await image.toByteData())!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

Widget _banner(GlobalKey key, String uid, {int seed = 0, String avatar = ''}) =>
    Center(
      child: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: 300,
          height: 112,
          child: NovaBannerGenerator(
            uid: uid,
            profile: UserProfile(bannerSeed: seed, avatarUrl: avatar),
          ),
        ),
      ),
    );

void main() {
  test('default, generated and custom covers are a single conflict unit', () {
    const old = 'https://example.org/legacy.png';
    final profile = UserProfile.fromMap({'banner': old, 'photoURL': old});
    final edited = profile.copy()..bio = 'Waves';
    expect(edited.publicChangesSince(profile), {'bio': 'Waves'});
    final generated = profile.copy()
      ..banner = ''
      ..bannerSeed = 743;
    final patch = generated.publicChangesSince(profile);
    expect(patch, {'bannerUrl': '', 'bannerSeed': 743});
    final restored = UserProfile.fromMap({...profile.toMap(), ...patch});
    expect(restored.banner, isEmpty);
    expect(restored.bannerSeed, 743);
    expect(restored.avatar, old);
    final custom = generated.copy()..banner = old;
    expect(custom.publicChangesSince(generated), {
      'bannerUrl': old,
      'bannerSeed': 0,
    });
    final reset = generated.copy()..bannerSeed = 0;
    expect(reset.publicChangesSince(generated), {
      'bannerUrl': '',
      'bannerSeed': 0,
    });
    for (final seed in [null, {}, -1, 1.5, 2147483648]) {
      expect(UserProfile.fromMap({'bannerSeed': seed}).bannerSeed, 0);
    }
  });

  test(
    'all eight directions are reachable without repeating the last palette',
    () {
      const uid = 'nova-reader-42';
      int seed = 0;
      final palettes = <NovaBannerPalette>{};
      for (final _ in NovaBannerPalette.values) {
        seed = NovaBannerGenerator.regenerate(uid, seed);
        expect(seed, inInclusiveRange(1, 0x7fffffff));
        palettes.add(NovaBannerGenerator.palette(seed));
      }
      expect(palettes, NovaBannerPalette.values.toSet());
    },
  );

  testWidgets(
    'same owner restores the same pixels, other seeds and identities differ',
    (tester) async {
      final key = GlobalKey();
      Future<Uint8List> pixels(String id, int seed) async {
        await tester.pumpWidget(_banner(key, id, seed: seed));
        return _pixels(tester, key);
      }

      final baseline = await pixels('reader-a', 0);
      expect(await pixels('reader-b', 0), isNot(orderedEquals(baseline)));
      final seed = NovaBannerGenerator.regenerate('reader-a', 0);
      final preview = await pixels('reader-a', seed);
      expect(preview, isNot(orderedEquals(baseline)));
      expect(await pixels('reader-a', 0), orderedEquals(baseline));
      expect(await pixels('reader-a', seed), orderedEquals(preview));
    },
  );

  testWidgets(
    'the local photo sampler separates the pink vinyl from the green background',
    (tester) async {
      final bytes = File('assets/img/bunny/48.webp').readAsBytesSync();
      final palette = await tester.runAsync(
        () => ArtworkPaletteService.instance.extractImage(MemoryImage(bytes)),
      );
      final colors = [palette!.primary, palette.secondary];
      expect(colors.any((c) => c.r > c.g + .2 && c.b > c.g), isTrue);
      expect(colors.any((c) => c.g > c.r + .2 && c.g > c.b), isTrue);
    },
  );

  testWidgets(
    'switching rapidly between images and the default never revives an old avatar tint',
    (tester) async {
      final bytes = File('assets/img/bunny/96.webp').readAsBytesSync();
      final key = GlobalKey();
      await tester.pumpWidget(_banner(key, 'self'));
      final pixels = await _pixels(tester, key);
      await tester.pumpWidget(
        _banner(
          key,
          'self',
          avatar: 'data:image/webp;base64,${base64Encode(bytes)}',
        ),
      );
      await tester.pumpWidget(_banner(key, 'self'));
      await tester.pumpAndSettle();
      expect(await _pixels(tester, key), orderedEquals(pixels));
    },
  );
}
