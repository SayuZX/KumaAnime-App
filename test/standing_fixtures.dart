import 'package:kumaanime/core/messages/nchatModels.dart';

const standingTime = 1800000000000;
const standingMember = '7afgT63b9NwqazE50cnAqPJoH112';

Map<String, dynamic> standingFixture(
  NChatStanding level, {
  String uid = standingMember,
  int now = standingTime,
  List<Map<String, dynamic>>? rows,
}) => {
  'standing': [
    'all_good',
    'limited',
    'very_limited',
    'at_risk',
    'suspended',
  ][level.index],
  'serverTimeMs': now,
  'restricted': [
    'watch',
    'media',
    'calls',
    'spaces',
    'messages',
    'nchat',
  ].take([0, 2, 4, 5, 6][level.index]).toList(),
  'violations':
      rows ??
      [
        if (level != NChatStanding.allGood)
          violationFixture(level: level, uid: uid),
      ],
};

Map<String, dynamic> violationFixture({
  String uid = standingMember,
  NChatStanding level = NChatStanding.limited,
  String id = 'case-1',
  String reason = 'Repeated promotional messages',
  String status = 'active',
  int? expires = standingTime + 3600000,
  Map<String, dynamic>? appeal,
}) => {
  'uid': uid,
  'id': id,
  'level': [
    'all_good',
    'limited',
    'very_limited',
    'at_risk',
    'suspended',
  ][level.index],
  'status': status,
  'reason': reason,
  'createdAt': standingTime - 3600000,
  'expiresAt': expires,
  'endedAt': status == 'active'
      ? null
      : status == 'expired'
      ? expires
      : standingTime,
  'appeal': appeal,
};

Map<String, dynamic> appealFixture({
  String status = 'pending',
  String? reason,
}) => {
  'text': 'This was an approved announcement.',
  'submittedAt': standingTime - 2000,
  'status': status,
  'reason': reason,
  'reviewedAt': status == 'pending' ? null : standingTime,
};
