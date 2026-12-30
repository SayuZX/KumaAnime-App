import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/leaderboard/rank_repository.dart';
import 'package:kumaanime/features/nchat/quests/quest_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final id = lookupAppLocalizations(const Locale('id'));

  test('legacy invite and paid verification are never part of claim all', () {
    final state = MissionState({
      'now': 1000,
      'day': 0,
      'resetAt': 86400000,
      'nextChange': 86400000,
      'streak': 2,
      'checkedIn': true,
      'wallet': {'balance': 7000},
      'quests': [
        {
          'id': 'verified_orbs',
          'completed': true,
          'claimed': false,
          'target': 6500,
          'spendOrbs': 6500,
        },
        {
          'id': 'invite_1_friend',
          'completed': true,
          'claimed': true,
          'progress': 3,
          'target': 1,
        },
        {
          'id': 'check',
          'key': 'check_daily_0',
          'completed': true,
          'claimed': false,
          'rewardOrbs': 2,
        },
        {
          'id': 'previous',
          'key': 'previous_daily_0',
          'completed': true,
          'claimed': true,
        },
      ],
      'history': [],
    });
    expect(state.quests.where((q) => q.ready).map((q) => q.id), ['check']);
    expect(state.quests.first.destination, 'verified');
    expect(state.quests[1].destination, 'referral');
  });

  test('campaign translations follow the active locale without discarding older single-language titles', () {
    final campaign = Mission({
      'id': 'rain',
      'title': 'Rain',
      'titleId': 'Hujan',
      'description': 'Watch an episode',
    });
    expect(campaign.title(en), 'Rain');
    expect(campaign.title(id), 'Hujan');
    expect(campaign.description(id, '1'), 'Watch an episode');
    expect(campaign.ready, isFalse);
  });

  test('pagination rejects reordered and expired results even without duplicate IDs', () {
    RankPage page(String revision, int end) => RankPage({
      'now': 1000,
      'resetAt': end,
      'revision': revision,
      'rows': [],
    });
    final first = page('original', 5000);
    expect(first.canAppend(page('original', 5000)), isTrue);
    expect(first.canAppend(page('changed', 5000)), isFalse);
    expect(first.canAppend(page('original', 9000)), isFalse);
  });
  test(
    'private leaderboard avatars suppress stale decoration and frame fields',
    () {
      final row = RankEntry({
        'id': 'hidden',
        'name': 'Rin',
        'position': 2,
        'value': 13,
        'avatarVisible': false,
        'avatar': 'private-photo',
        'frame': 'ember',
        'decoration': 'glow',
      });
      expect(row.avatarVisible, isFalse);
      expect([row.avatar, row.frame, row.decoration], everyElement(isEmpty));
    },
  );

  test('server position and movement survive search and pagination, with hidden avatar kept hidden', () {
    final board = RankPage({
      'now': 1000,
      'resetAt': 86400000,
      'personal': {'position': 510, 'value': 15, 'name': 'Rin', 'movement': -7},
      'rows': [
        {
          'id': 'rai',
          'rank': 5,
          'decoration': 'golden',
          'name': 'Rai',
          'position': 42,
          'movement': null,
          'value': 64,
          'avatar': '',
        },
      ],
      'next': 30,
    });
    expect(board.rows.single.position, 42);
    expect(board.rows.single.movement, isNull);
    expect(board.rows.single.avatar, isEmpty);
    expect(board.rows.single.rank?.title, 'Nova Master');
    expect(board.rows.single.decoration, 'golden');
    expect(board.personal?.position, 510);
    expect(board.personal?.movement, -7);
    expect(
      rankMetrics(en, 'user', 'weekly').keys,
      isNot(contains('seniority')),
    );
    expect(rankMetrics(en, 'user', 'all').keys, contains('seniority'));
  });
}
