import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

import 'preset.dart';

/// Device-local, like Audio FX. Output routes and runtime status are never saved.
class SpatialAudioPreferences {
  const SpatialAudioPreferences({
    this.preset = SpatialAudioPreset.off,
    this.custom,
  });
  final SpatialAudioPreset preset;
  final SpatialSettings? custom;
  SpatialSettings get settings => preset == SpatialAudioPreset.custom
      ? custom ?? preset.settings
      : preset.settings;

  static const _key = 'spatialAudio.v1';
  static Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : Hive.openBox(name);
  }

  static Future<SpatialAudioPreferences> load() async {
    final raw = (await _box()).get(_key);
    if (raw is! Map) return const SpatialAudioPreferences();
    final preset = SpatialAudioPreset.values
        .where((p) => p.name == raw['preset'])
        .firstOrNull;
    final custom = SpatialSettings.decode(raw['custom']);
    if (preset == null ||
        preset == SpatialAudioPreset.custom && custom == null) {
      return const SpatialAudioPreferences();
    }
    return SpatialAudioPreferences(preset: preset, custom: custom);
  }

  Future<void> save() async => (await _box()).put(_key, {
    'preset': preset.name,
    'custom': (custom ?? SpatialAudioPreset.custom.settings).values,
  });
}
