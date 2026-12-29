import 'package:flutter/services.dart';

abstract final class OrientationController {
  static const landscape = [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  static Future<void> enter() =>
      SystemChrome.setPreferredOrientations(landscape);

  static Future<void> restore(Map<String, Object?> snapshot) async {
    // Android's sensor and locked policies have no exact SystemChrome equivalent.
    if (snapshot['useRawOrientation'] == true) return;
    final names = snapshot['orientations'] as List;
    await SystemChrome.setPreferredOrientations([
      for (final name in names) DeviceOrientation.values.byName(name as String),
    ]);
  }
}
