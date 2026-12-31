import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/seasonal/services/badge_reward_service.dart';

class BadgeRepository {
  const BadgeRepository();

  Stream<String?> sessions() => FirebaseAuth.instance.userChanges()
      .map((user) => user == null || user.isAnonymous ? null : user.uid)
      .distinct();

  Stream<bool> connectivity() => Connectivity().onConnectivityChanged
      .map((links) => links.any((link) => link != ConnectivityResult.none))
      .distinct();

  Stream<Object?> revisions(String owner) => NovaStore.instance
      .doc('quest_states/$owner')
      .snapshots(serverOnly: true)
      .map((snapshot) => snapshot.data()?['progressionAt'])
      .distinct()
      .skip(1);

  Stream<Object?> rowRevisions() => NovaStore.instance
      .doc('nchat_meta/rank_user')
      .snapshots(serverOnly: true)
      .skip(1);

  Future<Map<String, dynamic>> request(
    String owner,
    String action,
    Map<String, dynamic> payload,
  ) => novaMemberCall('novaProgression', const Duration(seconds: 20), {
    'owner': owner,
    'action': action,
    if (action != 'badgeRows') 'seasonalVersion': BadgeRewardService.version,
    ...payload,
  });

  Box? get _cache {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  String _key(String uid) => 'nova.badges.v1:$uid';

  // Keep only the signed-in member's own snapshot, never another user's row.
  Map<String, dynamic>? cached(String uid) {
    try {
      final raw = _cache?.get(_key(uid));
      if (raw is! String) return null;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic> || data['uid'] != uid ||
          data['origin'] != novaApiBaseUrl || data['savedAt'] is! int ||
          data['now'] is! int) {
        return null;
      }
      final age = DateTime.now().millisecondsSinceEpoch - (data['savedAt'] as int);
      if (age < 0 || age > Duration.millisecondsPerDay) return null;
      data['now'] = (data['now'] as int) + age;
      return data;
    } on FormatException {
      return null;
    } on HiveError {
      return null;
    }
  }

  Future<void> store(String owner, Map<String, dynamic>? data) async {
    try {
      final cache = _cache;
      if (cache == null) return;
      if (data == null) {
        await cache.delete(_key(owner));
      } else {
        await cache.put(_key(owner), jsonEncode({
          ...data,
          'fresh': const [],
          'origin': novaApiBaseUrl,
          'savedAt': DateTime.now().millisecondsSinceEpoch,
        }));
      }
    } on HiveError {
      // The server remains authoritative while Hive is closing.
    } on IOException {
      // A completed claim must not fail because the local disk is full.
    }
  }
}
