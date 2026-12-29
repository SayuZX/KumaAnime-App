import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/data/hive.dart';

class Settings {
  Future<SettingsModal> getSettings() async {
    final box = await appBox();
    return SettingsModal.fromMap(box.get(HiveKey.settings.name) ?? const {});
  }

  Future<void> writeSettings(
    SettingsModal settings, {
    List<String> reset = const [],
    int? themeId,
  }) async {
    final box = await appBox();
    // No await between read and put: Hive exposes pending writes immediately.
    // Parallel slider, platform and appearance changes must merge, not replace.
    final current = Map<dynamic, dynamic>.of(
      box.get(HiveKey.settings.name) ?? const {},
    );
    for (final key in reset) {
      current.remove(key);
    }
    settings.toMap().forEach((key, value) {
      if (value != null) current[key] = value;
    });
    await box.putAll({
      HiveKey.settings.name: current,
      if (themeId != null) HiveKey.theme.name: themeId,
    });
    currentUserSettings = SettingsModal.fromMap(box.get(HiveKey.settings.name));
  }

  Future<void> resetToDefaults() async {
    final box = await appBox();
    final defaults = SettingsModal.fromMap({}).toMap();
    await box.put(HiveKey.settings.name, defaults);
    currentUserSettings = SettingsModal.fromMap(defaults);
  }

  Future<void> resetKeys(List<String> keys) =>
      writeSettings(SettingsModal(), reset: keys);
}
