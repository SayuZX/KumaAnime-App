import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

/// Board visits are independent of message read receipts and their privacy setting.
abstract final class BoardReads {
  static Box<dynamic> get _box => Hive.box(HiveBox.kumaanime.boxName);

  static String _key(String uid, String roomId) => 'boardRead:$uid:$roomId';

  static bool unseen(String uid, String roomId, DateTime? at) =>
      at != null &&
      at.microsecondsSinceEpoch > (_box.get(_key(uid, roomId)) as int? ?? 0);

  static Future<void> mark(String uid, String roomId, DateTime at) async {
    if (!unseen(uid, roomId, at)) return;
    try {
      await _box.put(_key(uid, roomId), at.microsecondsSinceEpoch);
    } on HiveError catch (error) {
      Logs.messages.log('Board read marker unavailable: ${error.runtimeType}');
    }
  }
}
