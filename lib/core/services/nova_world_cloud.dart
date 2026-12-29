import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaMemberCall;
import 'package:kumaanime/core/services/nova_world_store.dart';

const worldPeerLimit = 8;
const worldPeerLifetime = Duration(seconds: 8);
final _guild = RegExp(r'^[A-Z0-9_-]{1,24}$');
final _peerId = RegExp(r'^[a-f0-9]{24}$');
final _name = RegExp(r'^Luma [A-F0-9]{6}$');
const _motions = {
  'idle',
  'walk',
  'jog',
  'dash',
  'glide',
  'land',
  'run',
  'sprint',
  'jump',
  'swim',
  'climb',
  'dodge',
  'attack',
  'skill',
  'guard',
  'wave',
  'ride',
};

String? worldGuild(Object? code) {
  if (code is! String) return null;
  final value = code.trim().toUpperCase();
  return value.isEmpty || _guild.hasMatch(value) ? value : null;
}

bool _integer(Object? value, [int max = 9007199254740991]) =>
    value is int && value >= 0 && value <= max;

Map<String, dynamic>? worldPose(Object? raw) {
  if (raw is! Map ||
      !_motions.contains(raw['motion']) ||
      !_integer(raw['action'], 2147483647) ||
      !_integer(raw['coat'], 3))
    return null;
  for (final key in const ['x', 'y', 'z', 'facing']) {
    final v = raw[key];
    if (v is! num ||
        !v.isFinite ||
        v.abs() >
            (key == 'facing'
                ? 100000
                : key == 'y'
                ? 128
                : 264)) {
      return null;
    }
  }
  return {
    for (final key in const [
      'x',
      'y',
      'z',
      'facing',
      'motion',
      'coat',
      'action',
    ])
      key: raw[key],
  };
}

List<Map<String, dynamic>> worldPeers(Object? rows, int now) {
  final peers = <Map<String, dynamic>>[];
  if (rows is! List) return peers;
  final seen = <String>{};
  for (final row in rows.take(worldPeerLimit)) {
    if (row is! Map) continue;
    final id = row['id'];
    final name = row['name'];
    final at = row['at'];
    if (id is! String ||
        !_peerId.hasMatch(id) ||
        name is! String ||
        !_name.hasMatch(name) ||
        at is! int ||
        at > now ||
        now - at >= worldPeerLifetime.inMilliseconds)
      continue;
    final pose = worldPose(row);
    if (pose != null && seen.add(id))
      peers.add({'id': id, 'name': name, ...pose});
  }
  return peers;
}

Map<String, dynamic>? worldClan(Object? raw) {
  if (raw is! Map ||
      raw['name'] is! String ||
      raw['tag'] is! String ||
      (raw['name'] as String).length > 80 ||
      (raw['tag'] as String).length > 12 ||
      !_integer(raw['stage'], 5) ||
      !_integer(raw['xp']) ||
      !_integer(raw['level']) ||
      raw['level'] == 0 ||
      !_integer(raw['materials']) ||
      !_integer(raw['reputation']))
    return null;
  return {
    for (final field in const [
      'name',
      'tag',
      'stage',
      'xp',
      'level',
      'materials',
      'reputation',
    ])
      field: raw[field],
  };
}

class WorldSync {
  const WorldSync(this.remote, this.online);
  final WorldSave remote;
  final Map<String, dynamic> online;

  factory WorldSync.parse(Map data, WorldSave sent) {
    final revision = data['revision'];
    final savedAt = data['savedAt'];
    final payload = data['snapshot'];
    final name = data['name'];
    final clock = data['calendar'];
    final rows = data['board'];
    if (revision is! int ||
        revision < sent.revision ||
        savedAt is! int ||
        savedAt < 0 ||
        (payload != null && payload is! String) ||
        (sent.dirty && revision == sent.revision) ||
        (payload != null && revision == sent.revision) ||
        clock is! Map ||
        rows is! List ||
        name is! String ||
        !_name.hasMatch(name)) {
      throw const FormatException('invalid_world_sync');
    }
    if (payload is String) decodeWorldSave(payload);
    final start = clock['start'];
    final end = clock['end'];
    final now = clock['now'];
    if (start is! int ||
        end is! int ||
        now is! int ||
        now < start ||
        now >= end ||
        clock['seasonId'] != 'nova-$start' ||
        clock['premium'] is! bool ||
        !const {'sakura', 'amber', 'frost'}.contains(clock['theme']) ||
        end - start < const Duration(days: 30).inMilliseconds ||
        end - start > const Duration(days: 60).inMilliseconds) {
      throw const FormatException('invalid_world_calendar');
    }
    return WorldSync(
      WorldSave(
        payload: payload as String?,
        revision: revision,
        savedAt: savedAt,
      ),
      {
        'name': name,
        'connected': true,
        'clan': worldClan(data['clan']),
        'calendar': {
          for (final key in const [
            'now',
            'seasonId',
            'start',
            'end',
            'theme',
            'premium',
          ])
            key: clock[key],
        },
        'board': [
          for (final row in rows.take(20))
            if (row is Map &&
                row['name'] is String &&
                _name.hasMatch(row['name']) &&
                _integer(row['score'], 20000))
              {'name': row['name'], 'score': row['score']},
        ],
      },
    );
  }
}

/// World sync and room leases use the authenticated Nova VPS, not billing.
class NovaWorldCloud {
  NovaWorldCloud(this.uid);
  final String uid;

  void _checkAccount() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous || user.uid != uid) {
      throw const FormatException('world_account_changed');
    }
  }

  Future<Map> _call(
    String name,
    Map<String, dynamic> data,
    Duration limit,
  ) async {
    _checkAccount();
    final result = await novaMemberCall(name, limit, {...data, 'owner': uid});
    _checkAccount();
    return result;
  }

  Future<WorldSync> sync(WorldSave local) async {
    final data = await _call('worldSync', {
      'revision': local.revision,
      if (local.dirty) 'snapshot': local.payload,
    }, const Duration(seconds: 6));
    return WorldSync.parse(data, local);
  }

  Future<Map> presence(
    String operation,
    String guild, {
    String? ticket,
    Map<String, dynamic>? pose,
    int? sequence,
  }) => _call('worldPresence', {
    'op': operation,
    'guild': guild,
    if (ticket != null) 'ticket': ticket,
    if (pose != null) 'pose': pose,
    if (sequence != null) 'sequence': sequence,
  }, const Duration(seconds: 4));
}
