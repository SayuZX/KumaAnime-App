import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';

void main() {
  group('ClanConfig', () {
    const cfg = ClanConfig();

    test('level curve matches ClanApi.levelFor in tools/clan_api.gs', () {
      expect(cfg.levelFor(0), 1);
      expect(cfg.levelFor(999), 1);
      expect(cfg.levelFor(1000), 2);
      expect(cfg.levelFor(3999), 2);
      expect(cfg.levelFor(4000), 3);
      expect(cfg.levelFor(-50), 1);
    });

    test('capacity grows per level and stops at the maximum', () {
      expect(cfg.capacityFor(0), 20);
      expect(cfg.capacityFor(1000), 25);
      expect(cfg.capacityFor(1000000000), 100);
    });

    test('progress runs from the current level threshold to the next', () {
      expect(cfg.xpForLevel(1), 0);
      expect(cfg.xpForLevel(2), 1000);
      expect(cfg.xpForLevel(3), 4000);
      expect(cfg.levelProgress(0), 0);
      expect(cfg.levelProgress(2500), closeTo(0.5, 0.0001));
    });

    test('reads overrides from app_config/clans and ignores bad values', () {
      final parsed = ClanConfig.fromMap({
        'createCost': 40,
        'maxCapacity': -1,
        'levelXpUnit': 'x',
      });
      expect(parsed.createCost, 40);
      expect(parsed.maxCapacity, 100);
      expect(parsed.levelXpUnit, 1000);
    });

    test('defaults match the backend defaults', () {
      final gas = File('tools/clan_api.gs').readAsStringSync();
      int gasDefault(String key) =>
          int.parse(RegExp('$key: (\\d+)').firstMatch(gas)!.group(1)!);
      expect(cfg.createCost, gasDefault('createCost'));
      expect(cfg.kickCooldownHours, gasDefault('kickCooldownHours'));
      expect(cfg.disbandCooldownHours, gasDefault('disbandCooldownHours'));
      expect(cfg.baseCapacity, gasDefault('baseCapacity'));
      expect(cfg.capacityPerLevel, gasDefault('capacityPerLevel'));
      expect(cfg.maxCapacity, gasDefault('maxCapacity'));
      expect(cfg.levelXpUnit, gasDefault('levelXpUnit'));
      expect(cfg.inviteTtlHours, gasDefault('inviteTtlHours'));
    });
  });

  group('ClanPermissions follows the permission table', () {
    const leader = ClanPermissions(ClanMemberRole.leader);
    const vice = ClanPermissions(ClanMemberRole.viceLeader);
    const officer = ClanPermissions(ClanMemberRole.officer);
    const member = ClanPermissions(ClanMemberRole.member);
    const outsider = ClanPermissions(null);

    test('leader-only actions', () {
      for (final p in [vice, officer, member, outsider]) {
        expect(p.canEditInfo, isFalse);
        expect(p.canTransfer, isFalse);
        expect(p.canDisband, isFalse);
      }
      expect(
        leader.canEditInfo &&
            leader.canManageOfficers &&
            leader.canTransfer &&
            leader.canDisband,
        isTrue,
      );
    });

    test('vice leaders manage officers, not peers or leadership', () {
      expect(
        vice.canManageOfficers && vice.canInvite && vice.canReviewRequests,
        isTrue,
      );
      expect(
        vice.canAssign(ClanMemberRole.member, ClanMemberRole.officer),
        isTrue,
      );
      expect(
        vice.canAssign(ClanMemberRole.officer, ClanMemberRole.member),
        isTrue,
      );
      expect(
        vice.canAssign(ClanMemberRole.viceLeader, ClanMemberRole.member),
        isFalse,
      );
      expect(
        vice.canAssign(ClanMemberRole.member, ClanMemberRole.viceLeader),
        isFalse,
      );
      expect(vice.canKick(ClanMemberRole.viceLeader), isFalse);
      expect(
        officer.canAssign(ClanMemberRole.member, ClanMemberRole.officer),
        isFalse,
      );
      expect(
        leader.canAssign(ClanMemberRole.member, ClanMemberRole.viceLeader),
        isTrue,
      );
      expect(
        leader.canAssign(ClanMemberRole.member, ClanMemberRole.leader),
        isFalse,
      );
    });

    test('succession prefers deputies, then XP, seniority and stable uid', () {
      final members = [
        const ClanMember(uid: 'o', role: ClanMemberRole.officer, xp: 999),
        ClanMember(
          uid: 'a',
          role: ClanMemberRole.viceLeader,
          xp: 5,
          joinedAt: DateTime.utc(2026, 2),
        ),
        ClanMember(
          uid: 'c',
          role: ClanMemberRole.viceLeader,
          xp: 5,
          joinedAt: DateTime.utc(2026),
        ),
        ClanMember(
          uid: 'b',
          role: ClanMemberRole.viceLeader,
          xp: 5,
          joinedAt: DateTime.utc(2026),
        ),
      ];
      expect(ClanMember.successor(members)?.uid, 'b');
      expect(ClanMember.successor(members.reversed)?.uid, 'b');
      expect(
        ClanMember.successor([
          const ClanMember(uid: 'm', role: ClanMemberRole.member),
        ]),
        isNull,
      );
    });

    test('invites and approvals belong to leaders and officers', () {
      expect(leader.canInvite && officer.canInvite, isTrue);
      expect(leader.canReviewRequests && officer.canReviewRequests, isTrue);
      expect(
        member.canInvite || member.canReviewRequests || member.canAddMembers,
        isFalse,
      );
    });

    test('kicking needs a strictly higher role', () {
      expect(officer.canKick(ClanMemberRole.member), isTrue);
      expect(officer.canKick(ClanMemberRole.officer), isFalse);
      expect(officer.canKick(ClanMemberRole.leader), isFalse);
      expect(leader.canKick(ClanMemberRole.officer), isTrue);
      expect(member.canKick(ClanMemberRole.member), isFalse);
    });

    test('every member can chat, outsiders cannot', () {
      expect(leader.canChat && officer.canChat && member.canChat, isTrue);
      expect(outsider.canChat, isFalse);
    });
  });

  test('old clans keep XP while World records are projected independently', () {
    final legacy = Clan.fromMap({'name': 'Night Owls', 'totalXp': 321}, 'c');
    expect(legacy.totalXp, 321);
    expect(legacy.worldId, isEmpty);
    final clan = Clan.fromMap({
      'name': legacy.name,
      'totalXp': 700,
      'worldId': 'hall',
      'seasonXp': 91,
      'achievements': ['first_build'],
      'reputation': 100,
    }, 'c');
    expect(clan.totalXp, 700);
    expect(clan.seasonXp, 91);
    expect(clan.achievements, ['first_build']);
    expect(clan.reputation, 100);
  });

  test('World quests reset at UTC midnight, weekly claims only on Monday', () {
    final sunday = ClanWorldState.utcDay(DateTime.utc(2026, 12, 27, 23, 59));
    final state = ClanWorldState.fromMap({
      'day': sunday - 1,
      'week': (sunday + 3) ~/ 7,
      'weekly': 5,
      'claimed': ['build'],
      'progress': {'build': 4},
      'warehouse': {'wood': 3},
      'warehouseNames': {'wood': 'Kayu suzu'},
      'log': [
        {'time': 100, 'name': 'A', 'text': 'Stored wood'},
        {'time': 200, 'name': 'B', 'text': 'Collected wood'},
      ],
    });
    expect(state.claimed('build', sunday - 1), isTrue);
    expect(state.progress('build', sunday - 1), 4);
    expect(state.claimed('build', sunday), isFalse);
    expect(state.progress('build', sunday), 0);
    expect(state.weekly(sunday), 5);
    expect(state.weekly(sunday + 1), 0);
    expect(state.warehouse['wood'], 3);
    expect(state.warehouseNames['wood'], 'Kayu suzu');
    expect(state.log.first.time.millisecondsSinceEpoch, 200000);
  });

  group('names and tags', () {
    test('keys collapse case, spaces and punctuation like the backend', () {
      expect(ClanService.nameKey('Night  Owls'), 'nightowls');
      expect(ClanService.nameKey('night.owls'), 'nightowls');
      expect(ClanService.cleanName('  Night   Owls '), 'Night Owls');
    });

    test('local checks mirror the backend rejections', () {
      expect(ClanService.checkName('Night Owls'), isNull);
      expect(ClanService.checkName('No'), ClanNameIssue.invalid);
      expect(ClanService.checkName('Bad/Name'), ClanNameIssue.invalid);
      expect(ClanService.checkName('Official Fans'), ClanNameIssue.reserved);
      expect(ClanService.checkName('K0nt0l Army'), ClanNameIssue.inappropriate);
      expect(ClanService.checkTag('OWL'), isNull);
      expect(ClanService.checkTag('TOOLONG'), ClanNameIssue.invalid);
      expect(ClanService.checkTag('MOD'), ClanNameIssue.reserved);
      expect(ClanService.checkTag('SEX'), ClanNameIssue.inappropriate);
    });
  });

  group('ClanInvite', () {
    test('parses bare tokens and deep links', () {
      expect(ClanInvite.parseToken('abcd2345efgh'), 'abcd2345efgh');
      expect(
        ClanInvite.parseToken('kumaanime://clan?invite=ABCD2345EFGH'),
        'abcd2345efgh',
      );
      expect(ClanInvite.parseToken('  '), isNull);
      expect(ClanInvite.parseToken('kumaanime://clan?invite=../x'), isNull);
      expect(ClanInvite.linkFor('abc123'), 'kumaanime://clan?invite=abc123');
    });

    test('an invite without an expiry is treated as expired', () {
      expect(const ClanInvite(token: 't', clanId: 'c').expired, isTrue);
      expect(
        ClanInvite(
          token: 't',
          clanId: 'c',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
        ).expired,
        isFalse,
      );
    });
  });

  test('clan cards use current reward XP even if a previous level was cached', () {
    final projected = UserLevel.fromMap('reader', {'xp': 900, 'level': 2});
    expect(projected.level, 3);
    expect(UserLevel.fromMap('old', {'level': 2}).level, 2);
  });

  test('UserLevel drops a stale tag when the clan id is empty', () {
    final level = UserLevel.fromMap('u1', {
      'clanId': '',
      'clanTag': 'OWL',
      'clanRole': 'leader',
      'xp': 5,
    });
    expect(level.clanId, isNull);
    expect(level.clanTag, '');
    expect(level.clanRole, isNull);
    final member = UserLevel.fromMap('u1', {
      'clanId': 'c1',
      'clanTag': 'OWL',
      'clanRole': 'officer',
    });
    expect(member.clanTag, 'OWL');
    expect(member.clanRole, ClanMemberRole.officer);
  });
}
