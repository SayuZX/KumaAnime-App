import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

abstract final class UserPreferences {
  static final _key = HiveKey.userPreferences.name;

  static Future<UserPreferencesModal> getUserPreferences() async {
    final Map? saved;
    try {
      saved = (await appBox()).get(_key);
    } on Exception catch (error) {
      Logs.app.log('Preference read failed: $error');
      return UserPreferencesModal.defaults();
    }
    return saved == null || saved.isEmpty
        ? UserPreferencesModal.defaults()
        : UserPreferencesModal.fromMap(saved);
  }

  static Future<bool> saveUserPreferences(UserPreferencesModal changes) async {
    try {
      final box = await appBox();
      final Map? saved = box.get(_key);
      final merged = saved == null || saved.isEmpty
          ? UserPreferencesModal.defaults().toMap()
          : Map.of(saved);
      changes.toMap().forEach((key, value) {
        if (value != null) merged[key] = value;
      });
      await box.put(_key, merged);
      userPreferences = UserPreferencesModal.fromMap(merged);
      return true;
    } on HiveError catch (error) {
      Logs.app.log('Preference write failed: ${error.runtimeType}');
    } on IOException catch (error) {
      Logs.app.log('Preference write failed: ${error.runtimeType}');
    }
    return false;
  }
}
