import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:hive/hive.dart';

/// Shared boxes belong to the application, not to individual reads or pages.
Future<Box<dynamic>> appBox([HiveBox box = HiveBox.kumaanime]) async {
  final name = box.boxName;
  return Hive.isBoxOpen(name)
      ? Hive.box<dynamic>(name)
      : Hive.openBox<dynamic>(name);
}
