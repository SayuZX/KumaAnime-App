import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/nchatModels.dart' show nchatStandingFrom;
import 'package:kumaanime/features/nchat/standing/presentation.dart' show standingLabel;
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/requests/widgets/request_shared.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

final class NotificationActivity {
  NotificationActivity(this.row)
    : kind = row.data()['kind'] as String,
      read = row.data()['read'] == true,
      createdAt = (row.data()['createdAt'] as Timestamp).toDate(),
      payload = Map<String, String>.from(row.data()['payload'] as Map);

  final NovaRow row;
  final String kind;
  final bool read;
  final DateTime createdAt;
  final Map<String, String> payload;

  String label(AppLocalizations loc) => switch (kind) {
    'friend' => loc.ncNoticeFriend,
    'standing' => loc.ncStanding,
    'mention' => loc.ncNoticeMention,
    'reply' => loc.ncNoticeResponse,
    'reaction' => loc.ncNoticeReaction,
    'spaceInvite' => switch (payload['conversationKind']) {
      'clan' => loc.ncNoticeClan,
      'community' || 'channel' => loc.ncNoticeCommunity,
      _ => loc.ncNoticeGroup,
    },
    'clanInvite' => loc.ncNoticeClan,
    'quest' => loc.ncNoticeQuest,
    'achievement' => loc.ncNoticeAchievement,
    'subscription' =>
      payload['status'] == 'ended'
          ? loc.ncNoticeExpired
          : loc.ncNoticeSubscription,
    'event' => loc.ncNoticeEvent,
    'announcement' => loc.ncNoticeAnnouncement,
    'request' => loc.ncNoticeRequest,
    'contentRelease' => loc.nvRelease,
    _ => loc.ncNoticeCenter,
  };

  String detail(AppLocalizations loc) {
    final title = payload['title'] ?? '';
    if (kind == 'standing') {
      try {
        final level = nchatStandingFrom(payload['status']);
        return loc.ncStandingHeadline(standingLabel(loc, level));
      } on FormatException {
        return loc.ncStandingFailed;
      }
    }
    return switch (kind) {
      'quest'
          when loc.localeName.startsWith('id') &&
              (payload['titleId'] ?? '').isNotEmpty =>
        payload['titleId']!,
      'achievement' => switch (payload['badgeId']) {
        'member_1m' => loc.ncNoticeMonth,
        'member_1y' => loc.ncNoticeYear,
        'founding' => loc.ncNoticeFounding,
        'early_supporter' => loc.ncNoticeEarly,
        'beta_tester' => loc.ncNoticeTester,
        _ => title,
      },
      'request' => loc.reqStatusUpdate(
        title,
        requestStatusLabel(
          RequestStatus.fromName(payload['status'] ?? ''),
          loc,
        ),
      ),
      _ => title,
    };
  }

  Object get icon => switch (kind) {
    'friend' => AppIcons.userAdd01,
    'standing' => AppIcons.shieldUser,
    'mention' => AppIcons.at,
    'reply' => AppIcons.arrowTurnBackward,
    'reaction' => AppIcons.favourite,
    'spaceInvite' || 'clanInvite' => AppIcons.userGroup,
    'quest' => AppIcons.checkList,
    'achievement' => AppIcons.award01,
    'subscription' => AppIcons.crown,
    'event' => AppIcons.calendar03,
    'announcement' => AppIcons.megaphone01,
    'request' || 'contentRelease' => AppIcons.film01,
    _ => AppIcons.inbox,
  };
}
