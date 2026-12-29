import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/ui/theme/theme_presets.dart';
import 'package:kumaanime/core/data/hive.dart';

Future<ThemePreset> getTheme() async {
  final box = await appBox();
  final id = box.get(HiveKey.theme.name);
  final preset = id is int ? ThemePreset.fromId(id) : ThemePreset.nova;
  if (id != null && id != preset.id) {
    await box.put(HiveKey.theme.name, preset.id);
  }
  return preset;
}
