import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_config.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_look.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_store.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'a hostile gradient stays legible on a photo in either contrast mode',
    () {
      for (final high in [false, true]) {
        for (final (start, end) in [
          (Colors.black, Colors.white),
          (const Color(0xff777777), const Color(0xff818181)),
          (const Color(0xff00ff00), const Color(0xff0000ff)),
          (const Color(0xff6611aa), const Color(0xffff0066)),
        ]) {
          final bubble = NChatBubbleLook.resolve(
            start: start,
            finish: end,
            text: start,
            timestamp: end,
            reply: start,
            receipt: end,
            opacity: 65,
            highContrast: high,
          );
          for (final backdrop in [
            Colors.white,
            Colors.black,
            NovaPalette.darkAccent,
          ]) {
            for (final t in [0.0, .25, .5, .75, 1.0]) {
              final paint = Color.lerp(bubble.fill, bubble.end, t)!;
              final background =
                  Color.alphaBlend(paint, backdrop).computeLuminance() + .05;
              for (final ink in [
                bubble.text,
                bubble.timestamp,
                bubble.reply,
                bubble.receipt,
              ]) {
                final text = ink.computeLuminance() + .05;
                final ratio =
                    math.max(background, text) / math.min(background, text);
                expect(ratio, greaterThanOrEqualTo(high ? 7.0 : 4.5));
              }
            }
          }
        }
      }
    },
  );

  test(
    'a shared theme round trips both modes without local photo identifiers',
    () {
      final code = AppearanceConfig.exportTheme({
        'mode': 'amoled',
        'separate': true,
        'wallpaper': 'gallery',
        'galleryPath': 'private.jpg',
        'galleryDarkPath': 'secret.jpg',
        'dark.wallpaper': 'gradient',
        'dark.direction': 280,
        'incomingColor': 0xff001234,
        'outgoingEnd': 0xffabcdff,
        'quickReaction': 'private',
      });
      expect(code, isNot(contains('private')));
      expect(code, isNot(contains('secret')));
      final theme = AppearanceConfig.decode(code);
      final look = NChatLook(theme, AppColors.amoled);
      expect(look.paperId, 'gradient');
      expect(look.paper<int>('direction'), 280);
      expect(NChatLook(theme, AppColors.light).paperId, 'dots');
      expect(theme['outgoingEnd'], 0xffabcdff);
      expect(theme['incomingColor'], 0xff001234);
    },
  );

  test('invalid imported data never partly replaces a staged palette', () {
    final draft = AppearanceDraft(null)..change('incomingColor', 0xff345678);
    addTearDown(draft.dispose);
    for (final field in <String, Object>{
      'art': 'https://other.invalid/cover.jpg',
      'galleryPath': '../private',
      'dark.wallpaper': 'gallery',
      'opacity': 0,
      'fontSize': 999,
      'spacing': 6.0,
      'background': 0x22ffffff,
      'separate': 'false',
      'disableAnimations': true,
    }.entries) {
      final code = jsonEncode({
        'v': 1,
        'values': {'incomingColor': 0xff111111, field.key: field.value},
      });
      expect(() => draft.useTheme(code), throwsFormatException);
      expect(draft.values['incomingColor'], 0xff345678);
    }
    expect(
      () => draft.useTheme(' ' * (AppearanceConfig.maxBytes + 1)),
      throwsFormatException,
    );
    expect(
      () => draft.useTheme('{"v":2,"values":{"style":"nova"}}'),
      throwsFormatException,
    );
  });

  test('a room gallery override from another device cannot display the local account photo', () async {
    final box = await Hive.openBox('gallery-privacy', bytes: Uint8List(0));
    final store = NChatSettings.instance;
    addTearDown(() async {
      store.detach();
      await box.close();
    });
    store.attach(box, null);
    await AppearanceStore.apply(null, {
      'wallpaper': 'gallery', 'galleryPath': 'private.jpg',
      'dark.wallpaper': 'gallery', 'galleryDarkPath': 'night.jpg',
    });
    await AppearanceStore.apply('private', {'wallpaper': 'gallery', 'dark.wallpaper': 'gallery'});
    expect(AppearanceStore.read('private').containsKey('galleryPath'), isFalse);
    expect(AppearanceStore.read('private').containsKey('galleryDarkPath'), isFalse);
    expect(AppearanceStore.read('inherited')['galleryPath'], 'private.jpg');
    expect(AppearanceStore.read('inherited')['galleryDarkPath'], 'night.jpg');
    final draft = AppearanceDraft('private')..preset('rounded');
    addTearDown(draft.dispose);
    expect(await draft.save(), isTrue);
    expect(draft.dirty, isFalse);
    expect(NChatLook(AppearanceStore.read('private'), AppColors.dark).radius, 24);
  });

  test('wallpaper-only writes preserve separate bubble overrides and survive reopening', () async {
    final dir = await Directory.systemTemp.createTemp('nova-appearance');
    final box = await Hive.openBox('appearance', path: dir.path);
    final store = NChatSettings.instance;
    addTearDown(() async {
      store.detach();
      await box.close();
      await dir.delete(recursive: true);
    });
    store.attach(box, null);
    final global = AppearanceDraft(null)
      ..edit({'wallpaper': 'waves', 'padding': 15, 'mode': 'dark'});
    addTearDown(global.dispose);
    expect(await global.save(), isTrue);
    final room = AppearanceDraft('a')
      ..edit({'wallpaper': 'glow', 'padding': 8, 'quickReaction': 'a'});
    addTearDown(room.dispose);
    expect(await room.save(), isTrue);
    final draft = AppearanceDraft(null)
      ..edit({'wallpaper': 'gradient', 'direction': 230, 'padding': 12});
    addTearDown(draft.dispose);
    expect(await draft.applyWallpaper(['b'], all: false), isTrue);
    expect(AppearanceStore.read('b')['direction'], 230);
    expect(AppearanceStore.read('b')['padding'], 15);
    expect(AppearanceStore.read('a')['wallpaper'], 'glow');
    expect(await draft.save(), isTrue);
    expect(AppearanceStore.read(null)['wallpaper'], 'waves');
    final all = AppearanceDraft('b');
    addTearDown(all.dispose);
    expect(await all.applyWallpaper(store.rooms.toList(), all: true), isTrue);
    store.detach();
    store.attach(box, null);
    expect(AppearanceStore.read('a')['padding'], 8);
    expect(AppearanceStore.read('a')['quickReaction'], 'a');
    expect(AppearanceStore.read('a')['direction'], 230);
    expect(AppearanceStore.read('b')['padding'], 12);
    expect(store.overridden('wallpaper', room: 'b'), isFalse);
    final reset = AppearanceDraft('a')..reset(AppearanceConfig.bubbleKeys);
    addTearDown(reset.dispose);
    expect(reset.values['padding'], 12);
    expect(await reset.save(), isTrue);
    expect(AppearanceStore.read('a')['quickReaction'], 'a');
    expect(AppearanceStore.read('a')['padding'], 12);
  });
}
