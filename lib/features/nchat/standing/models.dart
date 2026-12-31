import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';

enum StandingRestriction {
  watch,
  media,
  calls,
  spaces,
  messages,
  nchat,
  images,
  stickers,
  voice,
  friends,
  createSpaces,
  profile,
  board,
  community,
  rooms,
  together,
}

enum ViolationStatus { active, expired, revoked }

enum AppealStatus { pending, approved, rejected }

extension StandingWire on NChatStanding {
  String get wire => switch (this) {
    NChatStanding.allGood => 'all_good',
    NChatStanding.limited => 'limited',
    NChatStanding.veryLimited => 'very_limited',
    NChatStanding.atRisk => 'at_risk',
    NChatStanding.suspended => 'suspended',
  };

  Set<StandingRestriction> get restrictions => {
    if (index >= NChatStanding.limited.index) ...{
      StandingRestriction.watch,
      StandingRestriction.media,
    },
    if (index >= NChatStanding.veryLimited.index) ...{
      StandingRestriction.calls,
      StandingRestriction.spaces,
    },
    if (index >= NChatStanding.atRisk.index) StandingRestriction.messages,
    if (this == NChatStanding.suspended) StandingRestriction.nchat,
  };
}

Never _invalid() => throw const FormatException('Invalid account standing');

String _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : _invalid();

DateTime _date(Object? value) =>
    value is int && value > 0 && value < 8640000000000000
    ? DateTime.fromMillisecondsSinceEpoch(value)
    : _invalid();

DateTime? _optionalDate(Object? value) => value == null ? null : _date(value);

T _status<T extends Enum>(List<T> values, Object? raw) =>
    values.firstWhere((item) => item.name == raw, orElse: _invalid);

Set<StandingRestriction> _features(Object? raw) {
  if (raw is! List || raw.length > StandingRestriction.values.length) _invalid();
  final result = <StandingRestriction>{};
  for (final value in raw) {
    if (!result.add(_status(StandingRestriction.values, value))) _invalid();
  }
  return Set.unmodifiable(result);
}

String? _code(Object? raw, List<String> codes) {
  if (raw == null) return null;
  return raw is String && codes.contains(raw) ? raw : _invalid();
}

class StandingAppeal {
  StandingAppeal._(
    this.text,
    this.status,
    this.submittedAt,
    this.reviewedAt,
    this.reason,
  );

  final String text;
  final AppealStatus status;
  final DateTime submittedAt;
  final DateTime? reviewedAt;
  final String? reason;

  factory StandingAppeal.parse(Object? data) {
    if (data is! Map) _invalid();
    final status = _status(AppealStatus.values, data['status']);
    final submitted = _date(data['submittedAt']);
    final reviewed = _optionalDate(data['reviewedAt']);
    final reason = data['reason'] == null ? null : _text(data['reason']);
    if ((status == AppealStatus.pending) != (reviewed == null) ||
        (reason == null) != (reviewed == null))
      _invalid();
    if (reviewed != null && reviewed.isBefore(submitted)) _invalid();
    return StandingAppeal._(
      _text(data['text']),
      status,
      submitted,
      reviewed,
      reason,
    );
  }
}

class StandingViolation {
  StandingViolation._({
    required this.id,
    required this.uid,
    required this.level,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.expiresAt,
    required this.endedAt,
    required this.appeal,
    required this.legacy,
    required this.custom,
    required this.features,
    required this.operation,
    required this.category,
    required this.severity,
  });

  final String id, uid, reason;
  final NChatStanding level;
  final ViolationStatus status;
  final DateTime? createdAt, expiresAt, endedAt;
  final StandingAppeal? appeal;
  final bool legacy, custom;
  final Set<StandingRestriction> features;
  final String? operation, category, severity;

  bool get active => status == ViolationStatus.active;
  bool get canAppeal => active && appeal == null;

  factory StandingViolation.parse(Object? data) {
    if (data is! Map) _invalid();
    final level = nchatStandingFrom(_text(data['level']));
    final status = _status(ViolationStatus.values, data['status']);
    final legacy = data['legacy'] == true;
    final custom = data.containsKey('features');
    if (custom && level == NChatStanding.suspended) _invalid();
    final created = legacy
        ? _optionalDate(data['createdAt'])
        : _date(data['createdAt']);
    final expires = _optionalDate(data['expiresAt']);
    final ended = _optionalDate(data['endedAt']);
    final appeal = data['appeal'] == null
        ? null
        : StandingAppeal.parse(data['appeal']);
    if (level == NChatStanding.allGood ||
        (expires == null && !legacy && level != NChatStanding.suspended) ||
        (created != null && expires != null && !expires.isAfter(created)) ||
        (status == ViolationStatus.expired &&
            (expires == null || ended != expires)) ||
        (created != null && ended != null && ended.isBefore(created)) ||
        (status == ViolationStatus.active &&
            appeal?.status == AppealStatus.approved) ||
        (status == ViolationStatus.active) != (ended == null))
      _invalid();
    return StandingViolation._(
      id: _text(data['id']),
      uid: _text(data['uid']),
      level: level,
      reason: legacy && data['reason'] == '' ? '' : _text(data['reason']),
      status: status,
      createdAt: created,
      expiresAt: expires,
      endedAt: ended,
      appeal: appeal,
      legacy: legacy,
      custom: custom,
      features: custom
          ? _features(data['features'])
          : Set.unmodifiable(level.restrictions),
      operation: data['operation'] == null ? null : _text(data['operation']),
      category: _code(data['category'], moderationCategories),
      severity: _code(data['severity'], moderationSeverities),
    );
  }

  static List<StandingViolation> parseList(Object? raw) {
    if (raw is! List) _invalid();
    final seen = <String>{};
    return List.unmodifiable(
      raw.map((row) {
        final item = StandingViolation.parse(row);
        if (!seen.add(item.id)) _invalid();
        return item;
      }),
    );
  }
}

class StandingSnapshot {
  StandingSnapshot._(
    this.level,
    this.restricted,
    this.violations,
    this.serverTime,
    this.nextExpiry,
    this.hasCustomRestrictions,
  );

  final NChatStanding level;
  final Set<StandingRestriction> restricted;
  final List<StandingViolation> violations;
  final DateTime serverTime;
  final DateTime? nextExpiry;
  final bool hasCustomRestrictions;

  factory StandingSnapshot.parse(Map<String, dynamic> data, String uid) {
    final level = nchatStandingFrom(_text(data['standing']));
    final serverTime = _date(data['serverTimeMs']);
    final restricted = _features(data['restricted']);
    final active = <StandingRestriction>{};
    final violations = StandingViolation.parseList(data['violations']);
    var highest = NChatStanding.allGood;
    var hasCustomRestrictions = false;
    DateTime? nextExpiry;
    for (final item in violations) {
      if (item.uid != uid || (item.endedAt?.isAfter(serverTime) ?? false))
        _invalid();
      if (!item.active) continue;
      active.addAll(item.features);
      if (item.custom && item.features.isNotEmpty) hasCustomRestrictions = true;
      if (item.level.index > highest.index) highest = item.level;
      final expires = item.expiresAt;
      if (expires == null) continue;
      if (!expires.isAfter(serverTime)) _invalid();
      if (nextExpiry == null || expires.isBefore(nextExpiry))
        nextExpiry = expires;
    }
    if (highest != level ||
        restricted.length != active.length ||
        !restricted.containsAll(active)) {
      _invalid();
    }
    return StandingSnapshot._(
      level,
      restricted,
      violations,
      serverTime,
      nextExpiry,
      hasCustomRestrictions,
    );
  }
}
