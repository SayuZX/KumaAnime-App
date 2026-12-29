import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> loadNovaFonts() async {
  final text = FontLoader('NotoSans');
  for (final face in ['Regular', 'Bold']) {
    text.addFont(rootBundle.load('lib/assets/fonts/NotoSans-$face.ttf'));
  }
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await Future.wait([text.load(), icons.load()]);
}

/// Capture the composed view, including overlays, without changing the layout,
/// elapsed test time, or the repaint boundaries of the widget under test.
Future<void> captureNova(WidgetTester tester, String name) async {
  const folder = String.fromEnvironment('NOVA_CAPTURE_DIR');
  if (folder.isEmpty) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: 2);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$folder/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
