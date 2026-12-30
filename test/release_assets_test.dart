import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/kumaFontVault.dart';
import 'package:kumaanime/features/app_icons/models/app_icon_model.dart';
import 'package:kumaanime/core/app/kumaHiddenAssets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('original emoji pack can be imported but cannot be substituted with arbitrary binary data', () async {
    final path = File('lib/assets/sealed/kuma_res_01.bin');
    final bytes = await path.readAsBytes();
    final font = await KumaFontVault.decodeOriginal(bytes);
    expect(
      ByteData.sublistView(font).getUint32(0),
      anyOf(0x00010000, 0x4f54544f, 0x74746366),
    );
    await (FontLoader(
      'NovaPackTest',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
    bytes[bytes.length - 1] ^= 1;
    await expectLater(
      KumaFontVault.decodeOriginal(bytes),
      throwsFormatException,
    );
  });

  test('each launcher option resolves a decodable WebP, without shipping old media or credentials', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = manifest.listAssets();
    expect(
      paths.where(
        (path) =>
            path.startsWith('assets/decorations/animated/') ||
            path.startsWith('lib/assets/sealed/') ||
            path.startsWith('assets/config/') ||
            path.contains('/cosmetics/') ||
            path == 'assets/decorations/bunny.png',
      ),
      isEmpty,
    );
    final icons = await AppIconModel.load();
    expect(icons.singleWhere((icon) => !icon.requiresPremium).id, 'default');
    expect(paths.where((path) => path.startsWith('assets/launcher_icons/') && path.endsWith('.png')), isEmpty);
    for (final icon in icons) {
      expect(paths, contains(icon.asset));
      final data = await rootBundle.load(icon.asset);
      expect(data.getUint32(8), 0x57454250);
      final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
      final frame = await codec.getNextFrame();
      expect(frame.image.width, frame.image.height);
      frame.image.dispose();
      codec.dispose();
    }
    for (final path in KumaHiddenAssets.allPaths.where(
      (p) => p.endsWith('.jpg') || p.endsWith('.png'),
    )) {
      final codec = await ui.instantiateImageCodec(
        KumaHiddenAssets.loadSync(path)!,
      );
      final frame = await codec.getNextFrame();
      expect(frame.image.width, greaterThan(0), reason: path);
      frame.image.dispose();
      codec.dispose();
    }
  });
}
