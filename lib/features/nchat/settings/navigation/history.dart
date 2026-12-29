import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

/// Read from the active Hive box so parallel account and settings routes never
/// overwrite one another's history. Deep links only store a catalog id.
class SettingsHistory {
  const SettingsHistory(this.owner);
  final String? owner;
  static const limit = 6;
  static List<String> promote(List<String> ids, String next) => [
    next,
    ...ids.where((id) => id != next).take(limit - 1),
  ];

  String get _key => 'nchat.recent.v1:${owner ?? 'guest'}';
  Box? get _box {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  List<String> read({bool searches = false}) {
    final state = _box?.get(_key);
    final list = state is Map ? state[searches ? 'searches' : 'recent'] : null;
    return list is List
        ? list.whereType<String>().take(limit).toList(growable: false)
        : const [];
  }

  Future<bool> store({String? id, String query = ''}) async {
    final box = _box;
    if (box == null) return false;
    try {
      final term = query.trim();
      if (id == null && term.isEmpty) {
        await box.delete(_key);
      } else {
        final queries = read(searches: true);
        final remember = term.isNotEmpty && term.length <= 80;
        await box.put(_key, {
          'recent': id == null ? read() : promote(read(), id),
          'searches': remember ? promote(queries, term) : queries,
        });
      }
      return true;
    } on HiveError {
      return false;
    } on IOException {
      return false;
    }
  }
}
