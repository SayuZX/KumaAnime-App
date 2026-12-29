import 'package:kumaanime/core/database/nova_store.dart';

enum CallType { voice, video }

enum CallStatus { ringing, ongoing, ended, declined, missed, cancelled, busy }

enum CallPhase {
  idle,
  preparing,
  ringing,
  connecting,
  ongoing,
  reconnecting,
  ending,
  ended,
}

enum CallStartResult {
  started,
  busy,
  blocked,
  permissionDenied,
  offline,
  failed,
}

enum CallEndReason { ended, declined, missed, cancelled, busy, failed }

DateTime? _callDate(dynamic raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is int && raw > 0 && raw <= 8640000000000000) {
    return DateTime.fromMillisecondsSinceEpoch(
      raw < 100000000000 ? raw * 1000 : raw,
    );
  }
  if (raw is String) return DateTime.tryParse(raw);
  return null;
}

Map<String, dynamic> _callMap(dynamic raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

class CallDoc {
  final String id;
  final String callerId;
  final String calleeId;
  final List<String> participants;
  final String convId;
  final CallType type;
  final CallStatus status;
  final Map<String, dynamic> offer;
  final Map<String, dynamic> answer;
  final String callerName;
  final String callerAvatar;
  final DateTime? createdAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;
  final String endedBy;
  final int offerRevision;
  final int answerRevision;
  final int restartRequested;
  final DateTime? callerSeen;
  final DateTime? calleeSeen;

  const CallDoc({
    required this.id,
    this.callerId = '',
    this.calleeId = '',
    this.participants = const [],
    this.convId = '',
    this.type = CallType.voice,
    this.status = CallStatus.ended,
    this.offer = const {},
    this.answer = const {},
    this.callerName = '',
    this.callerAvatar = '',
    this.createdAt,
    this.answeredAt,
    this.endedAt,
    this.endedBy = '',
    this.offerRevision = 0,
    this.answerRevision = 0,
    this.restartRequested = 0,
    this.callerSeen,
    this.calleeSeen,
  });

  factory CallDoc.fromMap(Map<String, dynamic> data, String id) {
    return CallDoc(
      id: id,
      callerId: (data['callerId'] ?? '').toString(),
      calleeId: (data['calleeId'] ?? '').toString(),
      participants: (data['participants'] is List)
          ? (data['participants'] as List).map((e) => e.toString()).toList()
          : const [],
      convId: (data['chatId'] ?? data['convId'] ?? '').toString(),
      type: typeOf(data['type']?.toString()),
      status: statusOf(data['status']?.toString()),
      offer: _callMap(data['offer']),
      answer: _callMap(data['answer']),
      callerName: (data['callerName'] ?? '').toString(),
      callerAvatar: (data['callerAvatar'] ?? '').toString(),
      createdAt: _callDate(data['createdAt']),
      answeredAt: _callDate(data['answeredAt']),
      endedAt: _callDate(data['endedAt']),
      endedBy: (data['endedBy'] ?? '').toString(),
      offerRevision: (data['offerRevision'] as num?)?.toInt() ?? 0,
      answerRevision: (data['answerRevision'] as num?)?.toInt() ?? 0,
      restartRequested: (data['restartRequested'] as num?)?.toInt() ?? 0,
      callerSeen: _callDate(data['callerSeen']),
      calleeSeen: _callDate(data['calleeSeen']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'callerId': callerId,
      'calleeId': calleeId,
      'participants': participants,
      'convId': convId,
      'type': type.name,
      'status': status.name,
      'offer': offer,
      'answer': answer,
      'callerName': callerName,
      'callerAvatar': callerAvatar,
      'createdAt': createdAt?.toIso8601String(),
      'answeredAt': answeredAt?.toIso8601String(),
      'endedAt': endedAt?.toIso8601String(),
      'endedBy': endedBy,
      if (offerRevision != 0) 'offerRevision': offerRevision,
      if (answerRevision != 0) 'answerRevision': answerRevision,
      if (restartRequested != 0) 'restartRequested': restartRequested,
      if (callerSeen != null) 'callerSeen': callerSeen!.toIso8601String(),
      if (calleeSeen != null) 'calleeSeen': calleeSeen!.toIso8601String(),
    };
  }

  bool get isTerminal =>
      status != CallStatus.ringing && status != CallStatus.ongoing;

  static CallStatus statusOf(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final value in CallStatus.values) {
      if (value.name == normalized) return value;
    }
    return CallStatus.ended;
  }

  static CallType typeOf(String? raw) =>
      (raw ?? '').trim().toLowerCase() == 'video'
      ? CallType.video
      : CallType.voice;
}

class IncomingCall {
  final String callId;
  final String callerUid;
  final String callerName;
  final String callerAvatar;
  final String convId;
  final CallType type;

  const IncomingCall({
    required this.callId,
    required this.callerUid,
    required this.callerName,
    required this.callerAvatar,
    required this.convId,
    required this.type,
  });
}
