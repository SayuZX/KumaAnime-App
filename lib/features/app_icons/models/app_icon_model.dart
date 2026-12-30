import 'dart:convert';

import 'package:flutter/services.dart';

class AppIconModel {
  const AppIconModel._(this.id, this.name, this.theme, this.asset);

  static const defaultId = 'default';
  static const _directory = 'assets/launcher_icons';
  final String id;
  final String name;
  final String theme;
  final String asset;

  bool get isDefault => id == defaultId;
  bool get requiresPremium => !isDefault;

  static Future<List<AppIconModel>> load() async {
    final json = await rootBundle.loadString('$_directory/catalog.json');
    final data = jsonDecode(json);
    if (data is! Map || data['icons'] is! List) {
      throw const FormatException('Missing launcher catalog');
    }
    final ids = <String>{};
    final icons = <AppIconModel>[];
    for (final row in data['icons'] as List) {
      if (row is! Map ||
          row['id'] is! String ||
          row['name'] is! String ||
          row['theme'] is! String ||
          row['preview'] is! String) {
        throw const FormatException('Invalid launcher entry');
      }
      final id = row['id'] as String;
      final original = id == defaultId;
      if (!ids.add(id) ||
          row['isDefault'] != original ||
          row['requiresPremium'] != !original) {
        throw const FormatException('Invalid launcher catalog');
      }
      icons.add(
        AppIconModel._(
          id,
          row['name'] as String,
          row['theme'] as String,
          '$_directory/${row['preview']}',
        ),
      );
    }
    if (!ids.contains(defaultId))
      throw const FormatException('Missing Default');
    return List.unmodifiable(icons);
  }
}
