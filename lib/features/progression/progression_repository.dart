import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import 'progress_state.dart';

class ProgressionRepository {
  const ProgressionRepository(this.owner);
  final String owner;

  Stream<Object?> profileRevisions() => NovaStore.instance
      .doc('nchat_meta/rank_user')
      .snapshots(serverOnly: true)
      .skip(1);

  Stream<Object?> revisions() => NovaStore.instance
      .doc('quest_states/$owner')
      .snapshots(serverOnly: true)
      .map((snapshot) => snapshot.data()?['progressionAt'])
      .distinct()
      .skip(1);

  Future<ProgressState> load({String? uid}) =>
      _call('state', {if (uid != null && uid != owner) 'uid': uid});

  Future<ProgressState> claim(String key) => _call('claim', {'key': key});

  Future<RewardPage> history(RewardClaim before) async {
    final data = await novaMemberCall(
      'novaProgression',
      const Duration(seconds: 20),
      {
        'owner': owner,
        'action': 'history',
        'before': {'at': before.at, 'key': before.key},
      },
    );
    try {
      final page = readRewardPage(data);
      if (page.claims.any((row) => row.at > before.at || row.key == before.key))
        throw _invalid;
      return page;
    } on TypeError {
      throw _invalid;
    } on FormatException {
      throw _invalid;
    }
  }

  Future<ProgressState> showcase(List<String> pinned, String privacy) =>
      _call('showcase', {'pinned': pinned, 'privacy': privacy});

  Future<ProgressState> _call(
    String action,
    Map<String, dynamic> payload,
  ) async {
    final data = await novaMemberCall(
      'novaProgression',
      const Duration(seconds: 20),
      {'owner': owner, 'action': action, 'rankVersion': 2, ...payload},
    );
    final state = parse(data, uid: payload['uid'] as String? ?? owner);
    if (owner == state.uid && state.fresh.isNotEmpty) {
      await _store({...pending(), ...state.fresh}.toList());
    }
    return state;
  }

  ProgressState parse(Map<String, dynamic> data, {required String uid}) {
    try {
      final state = ProgressState(data);
      if (state.uid != uid ||
          (owner == uid && !ProgressState.visibility.contains(state.privacy))) {
        throw const FormatException('invalid_progress_user');
      }
      return state;
    } on TypeError {
      throw _invalid;
    } on ArgumentError {
      throw _invalid;
    } on FormatException {
      throw _invalid;
    }
  }

  static const _invalid = NovaMemberException('internal', 'invalid_response');

  // Login may unlock an achievement before there is a visible route. Store
  // only presentation IDs. Completion and claims always come from the server.
  String get _key => 'nova.progress.unlocks:$owner';
  Box? get _box {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  List<String> pending() =>
      (_box?.get(_key) as List? ?? const []).whereType<String>().toList();

  Future<void> acknowledge(Set<String> shown) =>
      _store(pending()..removeWhere(shown.contains));

  Future<void> _store(List<String> ids) async {
    try {
      await _box?.put(_key, ids);
    } on HiveError {
      // A closing box cannot roll back an already committed reward.
    } on IOException {
      // The same achievements remain available in the collection.
    }
  }
}
