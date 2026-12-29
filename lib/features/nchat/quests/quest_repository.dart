import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import 'period.dart';

typedef QuestData = Map<String, dynamic>;

String localizedQuestText(AppLocalizations loc, QuestData data, String field) {
  final translated = MonetizationRead.str(data['${field}Id']);
  return loc.localeName.startsWith('id') && translated.isNotEmpty
      ? translated
      : MonetizationRead.str(data[field]);
}

class Mission {
  Mission(this.data)
    : id = data['id'] as String,
      key = MonetizationRead.str(data['key']),
      target = MonetizationRead.nonNeg(data['target']),
      progress = MonetizationRead.nonNeg(data['progress']),
      reward = MonetizationRead.nonNeg(data['rewardOrbs']),
      end = MonetizationRead.nonNeg(data['end']);

  final QuestData data;
  final String id, key;
  final int target, progress, reward, end;
  bool get verified => id == 'verified_orbs';
  bool get referral => id == 'invite_1_friend';
  bool get claimed => data['claimed'] == true || data['claimedAt'] != null;
  bool get complete => data['completed'] == true;
  bool get ready => complete && !claimed && key.isNotEmpty;
  String get category => verified
      ? 'achievement'
      : referral
      ? 'social'
      : data['category'] as String;
  bool get legacy => verified || referral;
  String get sponsor => MonetizationRead.str(data['sponsor']);
  String get objective => MonetizationRead.str(data['objective']);
  String get destination => verified
      ? 'verified'
      : referral
      ? 'referral'
      : MonetizationRead.str(data['destination']);
  String get artwork => MonetizationRead.str(data['bannerUrl']).isNotEmpty
      ? data['bannerUrl'] as String
      : MonetizationRead.str(data['thumbUrl']);
  String get multiplier => MonetizationRead.str(data['multiplier']);
  String title(AppLocalizations loc) {
    if (verified) return loc.orbsVerifiedTitle;
    if (referral) {
      final name = ReferralService.instance.config.value.title;
      return name.isEmpty ? loc.orbsEventTitle : name;
    }
    return localizedQuestText(loc, data, 'title');
  }

  String description(AppLocalizations loc, String formattedTarget) {
    if (verified)
      return claimed
          ? loc.orbsVerifiedOwned
          : loc.orbsVerifiedSubtitle(formattedTarget);
    if (referral) {
      final text = ReferralService.instance.config.value.description;
      return text.isEmpty
          ? loc.novaQuestInviteHint
          : '$text\n${loc.novaQuestInviteHint}';
    }
    final description = localizedQuestText(loc, data, 'description');
    if (description.isNotEmpty) return description;
    return switch (objective) {
      'message' || 'community' => loc.novaQuestSocialHint,
      'level' => loc.novaQuestLevelHint,
      'checkin' || 'streak' => loc.novaQuestLogin,
      'world' => loc.novaQuestWorldHint,
      'watch' => loc.novaQuestWatch,
      'clan' => loc.novaQuestClan,
      'event' => loc.novaQuestEventHint,
      'referral' => loc.novaQuestInviteHint,
      _ => '',
    };
  }
}

class MissionState {
  MissionState(QuestData data)
    : clock = ServerClock(data['now'] as int),
      day = data['day'] as int,
      resetAt = data['resetAt'] as int,
      nextChange = data['nextChange'] as int,
      checkedIn = data['checkedIn'] == true,
      streak = data['streak'] as int,
      balance = MonetizationRead.nonNeg(
        MonetizationRead.map(data['wallet'])['balance'],
      ),
      quests = (data['quests'] as List)
          .map((q) => Mission(MonetizationRead.map(q)))
          .toList(),
      history = (data['history'] as List)
          .map((q) => Mission(MonetizationRead.map(q)))
          .toList(),
      hasMore = data['hasMore'] == true;

  final ServerClock clock;
  final int day, resetAt, nextChange, streak, balance;
  final bool checkedIn, hasMore;
  final List<Mission> quests, history;
}

class QuestRepository {
  QuestRepository(this.owner);
  final String owner;
  final _api = MonetizationBackend.instance;

  Stream<QuestData> watch() => NovaStore.instance
      .doc('quest_states/$owner')
      .snapshots(serverOnly: true)
      .map((snap) => snap.data() ?? const <String, dynamic>{});

  Future<QuestData> _call(String action, QuestData payload) async {
    if (_api.uid != owner)
      throw const MonetizationException('unauthenticated', 'account_changed');
    final result = await _api.call(action, payload);
    if (_api.uid != owner)
      throw const MonetizationException('unauthenticated', 'account_changed');
    return result;
  }

  Future<MissionState> load({Mission? before}) async {
    final data = await _call('quest.state', {
      if (before != null)
        'before': {'key': before.key, 'at': before.data['at']},
    });
    if (data['now'] is! int ||
        data['quests'] is! List ||
        data['history'] is! List) {
      throw const FormatException('invalid_mission_state');
    }
    return MissionState(data);
  }

  Future<QuestData> checkIn(int day) =>
      _call('quest.claim', {'action': 'checkin', 'day': day});

  Future<QuestData> claim(List<Mission> items) => _call(
    'quest.claim',
    items.length == 1
        ? {
            'action': 'claim',
            'questId': items.single.id,
            'key': items.single.key,
          }
        : {
            'action': 'all',
            'allowPartial': true,
            'keys': [for (final item in items) item.key],
          },
  );
}
