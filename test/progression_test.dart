import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/progression/progress_state.dart';
import 'package:kumaanime/features/progression/progression_controller.dart';

import 'fixtures/progression_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestProgressRepository repository;
  late ProgressionController controller;
  setUp(() {
    repository = TestProgressRepository();
    controller = ProgressionController(repository);
  });
  tearDown(() async {
    controller.dispose();
    await repository.updates.close();
  });

  test('new and legacy ladders preserve XP and distinguish seasonal history', () {
    final modern = ProgressState(progressData()
      ..['seasonRank'] = 9
      ..['seasonXp'] = 250000
      ..['seasonHistory'] = [
        {'rank': 9, 'xp': 250000, 'at': stamp, 'seasonId': 'nova-41'},
      ]
      ..['thresholds'] = [...thresholds.take(9), 240000]);
    expect(modern.seasonRank, NovaRank.god);
    expect(modern.thresholds.last, 240000);
    expect(modern.seasonHistory.single.rank, NovaRank.god);
    expect(modern.history.single.rank, NovaRank.gold);
    final data = progressData()..remove('thresholds');
    (data['ranks'] as List).removeLast();
    final legacy = ProgressState(data);
    expect(legacy.thresholds, thresholds.take(9));
    expect(legacy.seasonHistory, isEmpty);
    expect(legacy.xp, modern.xp);
  });

  test('seasonal mission and achievement claim keys are independent and taps are single-flight', () async {
    await controller.refresh();
    final mission = controller.state!.missions.single;
    final ready = Completer<ProgressState>();
    repository.onClaim = () => ready.future;
    final first = controller.claim(mission);
    expect(await controller.claim(mission), isFalse);
    expect(
      await controller.claim(controller.state!.achievement('seasonal')!),
      isFalse,
    );
    expect(repository.calls, ['state', 'claim:mission_seasonal_0']);
    final updated = progressData();
    updated['missions'] = [
      progressItem('seasonal', mission: true, completed: true, claimed: true),
    ];
    ready.complete(ProgressState(updated));
    expect(await first, isTrue);
    expect(await controller.claim(mission), isFalse);
    expect(controller.state!.achievement('seasonal')!.claimable, isTrue);
  });

  test(
    'showcase enforces completion, order, cap and visibility before submitting',
    () async {
      await controller.refresh();
      expect(await controller.showcase(['anime'], 'friends'), isFalse);
      expect(await controller.showcase(['start', 'start'], 'friends'), isFalse);
      expect(
        await controller.showcase([
          'start',
          'movie',
          'clan',
          'event',
        ], 'friends'),
        isFalse,
      );
      expect(await controller.showcase(['movie'], 'public'), isFalse);
      expect(await controller.showcase(['movie', 'start'], 'nobody'), isTrue);
      expect(repository.calls, ['state', 'showcase:nobody:movie,start']);
      expect(controller.state!.showcase.map((item) => item.id), [
        'movie',
        'start',
      ]);
      expect(controller.state!.privacy, 'nobody');
    },
  );

  test('a refresh during a write reconciles server state but denial removes all private data', () async {
    await controller.refresh();
    final pending = Completer<ProgressState>();
    repository.onClaim = () => pending.future;
    final request = controller.claim(controller.state!.achievement('start')!);
    await controller.refresh();
    await controller.refresh();
    pending.complete(ProgressState(progressData(claimed: true)));
    await request;
    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, ['state', 'claim:achievement_start_0', 'state']);
    expect(controller.state!.achievement('start')!.claimed, isTrue);
    repository.onLoad = () async =>
        throw const NovaMemberException('unavailable', 'network_unavailable');
    await controller.refresh();
    expect(controller.state!.achievement('start')!.claimed, isTrue);
    repository.onLoad = () async =>
        throw const NovaMemberException('permission-denied', 'denied');
    await controller.refresh();
    expect(controller.state, isNull);
    expect(controller.denied, isTrue);
  });

  test(
    'a newer claim replaces the history cursor and rejects late pages',
    () async {
      repository.data['claimsMore'] = true;
      final older = Completer<RewardPage>();
      repository.onMore = (before) {
        expect(before.at, stamp);
        expect(before.key, 'achievement_start_0');
        return older.future;
      };
      await controller.refresh();
      final request = controller.loadMore();
      final oldPage = controller.state!.rewards;
      repository.data = progressData();
      repository.data['claims'].first['key'] = 'rank_0';
      await controller.refresh();
      older.complete(oldPage);
      await request;
      expect(controller.older, isEmpty);
      expect(controller.hasMore, isFalse);
      expect(controller.state!.rewards.claims.single.key, 'rank_0');
    },
  );

  test('peer comparisons discard data on access loss and cannot mutate another user', () async {
    final peer = ProgressionController(repository, subject: 'other');
    addTearDown(peer.dispose);
    repository.data = progressData(uid: 'other');
    await peer.refresh();
    expect(await peer.claim(peer.state!.achievement('start')!), isFalse);
    expect(await peer.showcase(['movie'], 'everyone'), isFalse);
    repository.onLoad = () async =>
        throw const NovaMemberException('permission-denied', 'private');
    repository.updates.add(1);
    await Future<void>.delayed(Duration.zero);
    expect(peer.state, isNull);
    expect(peer.denied, isTrue);
  });

  test('malformed or mismatched owner states fail closed', () {
    for (final input in [
      progressData(uid: 'other'),
      progressData(pinned: ['anime']),
      progressData()..['rank'] = 10,
      progressData()..['thresholds'] = [0, 800, 800],
      progressData()..['nextLevelXp'] = 0,
      progressData()..['resetAt'] = stamp,
      progressData()..['claims'] = [<String, dynamic>{}],
      progressData()
        ..['claims'] = []
        ..['claimsMore'] = true,
    ]) {
      expect(
        () => repository.parse(input, uid: 'rose'),
        throwsA(isA<NovaMemberException>()),
      );
    }
  });
}
