import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';

enum CallLane { incoming, outgoing, room }

enum HistoryFilter { all, missed, incoming, outgoing, voice, video, group }

DateTime? _date(Object? value) => switch (value) {
  Timestamp time => time.toDate(),
  DateTime time => time,
  String text => DateTime.tryParse(text),
  int epoch when epoch > 0 && epoch <= 8640000000000000 =>
    DateTime.fromMillisecondsSinceEpoch(
      epoch < 100000000000 ? epoch * 1000 : epoch,
    ),
  _ => null,
};

/// Only the display projection crosses the live query / device cache boundary.
final class CallRecord {
  const CallRecord({
    required this.id,
    required this.lane,
    required this.type,
    required this.status,
    required this.conversationId,
    required this.peer,
    required this.roomId,
    required this.title,
    required this.created,
    required this.answered,
    required this.ended,
  });

  final String id;
  final CallLane lane;
  final CallType type;
  final CallStatus status;
  final String conversationId;
  final String peer;
  final String roomId;
  final String title;
  final DateTime? created;
  final DateTime? answered;
  final DateTime? ended;

  static CallRecord? parse(
    String owner,
    CallLane lane,
    String id,
    Map<String, dynamic> data,
  ) {
    if (owner.isEmpty || id.isEmpty) return null;
    final incoming = lane == CallLane.incoming;
    final room = lane == CallLane.room;
    if (!room && data[incoming ? 'calleeId' : 'callerId'] != owner) return null;
    final other = room ? '' : data[incoming ? 'callerId' : 'calleeId'];
    return CallRecord(
      id: id,
      lane: lane,
      type: CallDoc.typeOf(data['type']?.toString()),
      status: CallDoc.statusOf(data['status']?.toString()),
      conversationId: (data['chatId'] ?? data['convId'] ?? '').toString(),
      peer: other is String && other != owner ? other : '',
      roomId: room ? (data['roomId'] ?? '').toString() : '',
      title:
          (data[room
                      ? 'title'
                      : incoming
                      ? 'callerName'
                      : 'calleeName'] ??
                  '')
              .toString()
              .trim(),
      created: _date(data['createdAt']),
      answered: _date(data['answeredAt']),
      ended: _date(data['endedAt']),
    );
  }

  bool get group => lane == CallLane.room;
  bool get incoming => lane == CallLane.incoming;
  bool get video => type == CallType.video;
  bool get live => status == CallStatus.ongoing || status == CallStatus.ringing;
  bool get missed =>
      incoming &&
      (status == CallStatus.missed || status == CallStatus.cancelled);
  String get key => group ? 'room:$id' : 'direct:$id';
  int get missedAt => (ended ?? created)?.millisecondsSinceEpoch ?? 0;

  Duration? duration({DateTime? now}) {
    final start = answered;
    final end = ended ?? (status == CallStatus.ongoing ? now : null);
    if (start == null || end == null || end.isBefore(start)) return null;
    return end.difference(start);
  }

  bool matches(HistoryFilter filter) => switch (filter) {
    HistoryFilter.all => true,
    HistoryFilter.missed => missed,
    HistoryFilter.incoming => incoming,
    HistoryFilter.outgoing => lane == CallLane.outgoing,
    HistoryFilter.voice => !video,
    HistoryFilter.video => video,
    HistoryFilter.group => group,
  };

  Map<String, dynamic> forCache(String owner, {String? peerName}) => {
    'id': id,
    if (group) ...{
      'roomId': roomId,
      'title': title,
    } else ...{
      'callerId': incoming ? peer : owner,
      'calleeId': incoming ? owner : peer,
      (incoming ? 'callerName' : 'calleeName'): peerName ?? title,
    },
    'convId': conversationId,
    'type': type.name,
    'status': status.name,
    'createdAt': created?.toUtc().toIso8601String(),
    'answeredAt': answered?.toUtc().toIso8601String(),
    'endedAt': ended?.toUtc().toIso8601String(),
  };

  static int newestFirst(CallRecord a, CallRecord b) {
    final byDate = (b.created?.microsecondsSinceEpoch ?? -1).compareTo(
      a.created?.microsecondsSinceEpoch ?? -1,
    );
    if (byDate != 0) return byDate;
    final byId = b.id.compareTo(a.id);
    return byId != 0 ? byId : a.lane.index.compareTo(b.lane.index);
  }
}

/// Consecutive completed calls only. A live session always owns its own row.
Iterable<List<CallRecord>> groupCalls(Iterable<CallRecord> records) sync* {
  List<CallRecord>? group;
  for (final row in records) {
    final last = group?.last;
    final at = row.created?.toLocal();
    final before = last?.created?.toLocal();
    if (last == null ||
        last.live ||
        row.live ||
        at == null ||
        before == null ||
        at.year != before.year ||
        at.month != before.month ||
        at.day != before.day ||
        row.lane != last.lane ||
        row.type != last.type ||
        row.status != last.status ||
        row.conversationId != last.conversationId ||
        (row.group
            ? row.roomId.isEmpty || row.roomId != last.roomId
            : row.peer.isEmpty || row.peer != last.peer)) {
      if (group != null) yield group;
      group = [row];
    } else {
      group!.add(row);
    }
  }
  if (group != null) yield group;
}

final class CallWindow {
  List<CallRecord> head = const [];
  final _older = <String, CallRecord>{};
  Iterable<CallRecord> get rows => head.followedBy(_older.values);

  /// Preserve rows displaced by a new call without retaining deleted rows.
  /// A completely replaced window has no proof of continuity: re-page it.
  bool replaceHead(List<CallRecord> next, {required bool full}) {
    final ids = next.map((row) => row.id).toSet();
    final continuous = full && head.any((row) => ids.contains(row.id));
    if (continuous) {
      for (final old in head) {
        if (!ids.contains(old.id) &&
            CallRecord.newestFirst(old, next.last) > 0) {
          _older[old.id] = old;
        }
      }
      _older.removeWhere(
        (_, row) => CallRecord.newestFirst(row, next.last) <= 0,
      );
    } else {
      _older.clear();
    }
    head = next;
    return continuous;
  }

  void append(Iterable<CallRecord> next) {
    for (final row in next) {
      if (head.isEmpty || CallRecord.newestFirst(row, head.last) > 0) {
        _older[row.id] = row;
      }
    }
  }

  static List<CallRecord> merge(Iterable<CallWindow> windows) {
    final unique = <String, CallRecord>{};
    for (final window in windows) {
      for (final row in window.rows) {
        unique[row.key] = row;
      }
    }
    return unique.values.toList(growable: false)..sort(CallRecord.newestFirst);
  }
}

final class MissedReads {
  MissedReads(this.through, Iterable<String> ids) : individual = ids.toSet();

  final int through;
  final Set<String> individual;

  bool unread(CallRecord row) =>
      row.missed &&
      (row.missedAt == 0 ? through == 0 : row.missedAt > through) &&
      !individual.contains(row.id);

  Map<String, dynamic> mark(CallRecord row) => {
    'readMissedCalls': [
      row.id,
      ...individual.where((id) => id != row.id).take(99),
    ],
  };

  Map<String, dynamic> markAll(Iterable<CallRecord> rows) {
    var end = through;
    for (final row in rows) {
      if (row.missed && row.missedAt > end) end = row.missedAt;
    }
    final covered = {
      for (final row in rows)
        if (row.missed) row.id,
    };
    return {
      'callHistoryReadThrough': end == 0 ? 1 : end,
      'readMissedCalls': [
        for (final id in individual)
          if (!covered.contains(id)) id,
      ],
    };
  }
}
