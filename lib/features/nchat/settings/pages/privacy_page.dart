import 'package:flutter/foundation.dart' show setEquals;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../controllers/settings.dart';
import '../widgets/preference.dart';

import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

import '../widgets/contact_picker.dart';

class NChatPrivacyPage extends StatelessWidget {
  const NChatPrivacyPage({super.key});
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final profile = {
      'avatarPrivacy': l.nsAvatarPrivacy,
      'bannerPrivacy': l.nsBannerPrivacy,
      'bioPrivacy': l.nsBioPrivacy,
      'friendsPrivacy': l.nsFriendsPrivacy,
      'boardPrivacy': l.nsBoardPrivacy,
      'wishlistPrivacy': l.nsWishlistPrivacy,
      'achievementPrivacy': l.nsAchievementPrivacy,
      'connectionsPrivacy': l.nsConnectionsPrivacy,
    };
    final activity = {
      'activityPrivacy': l.nsActivityPrivacy,
      'watchingPrivacy': l.nsWatchingPrivacy,
      'listeningPrivacy': l.nsListeningPrivacy,
      'worldPrivacy': l.nsWorldPrivacy,
    };
    final contact = {
      'messagePrivacy': l.nsMessagePrivacy,
      'callPrivacy': l.nsCallPrivacy,
      'videoCallPrivacy': l.nsVideoCallPrivacy,
      'friendPrivacy': l.nsFriendPrivacy,
      'invitePrivacy': l.nsInvitePrivacy,
      'communityInvitePrivacy': l.nsCommunityInvitePrivacy,
      'clanInvitePrivacy': l.nsClanInvitePrivacy,
      'mentionPrivacy': l.nsMentionPrivacy,
      'forwardPrivacy': l.nsForwardPrivacy,
    };
    final choices = {
      'everyone': l.nsEveryone,
      'friends': l.nsFriendsOnly,
      'mutual': l.nsMutual,
      'selected': l.nsSelected,
      'nobody': l.nsNobody,
    };
    final store = NChatSettings.instance;
    List<Widget> fields(Map<String, String> items) => [
      for (final e in items.entries)
        Preference(e.key, e.value, options: choices),
    ];
    return SettingsPanel(
      title: l.nchatAccountPrivacy,
      keys: const [],
      children: [
        NChatSettingsSection(label: l.nsProfileInfo, children: fields(profile)),
        NChatSettingsSection(
          label: l.spMyActivity,
          children: [
            Preference('onlinePrivacy', l.nsOnlinePrivacy,
                visibilityFlag: 'showOnline', options: choices),
            Preference('lastSeenPrivacy', l.nsLastSeenPrivacy,
                visibilityFlag: 'showLastSeen', options: choices),
            ...fields(activity),
          ],
        ),
        NChatSettingsSection(
          label: l.nsCommunication,
          children: [
            ...fields(contact),
            Preference('sendReadReceipts', l.nsSendReadReceipts),
          ],
        ),
        NChatSettingsSection(
          label: l.nsExceptions,
          footer: l.nsExceptionHint,
          children: [
            for (final e in {
              'selected': l.nsSelected,
              'alwaysAllow': l.nsAlwaysAllow,
              'neverAllow': l.nsNeverAllow,
            }.entries)
              ValueListenableBuilder<int>(
                valueListenable: store.changes(e.key),
                builder: (context, _, _) {
                  final contacts = store.list(e.key);
                  return NChatSettingsRow(
                    label: e.value,
                    value: l.nsContactCount(contacts.length),
                    onTap: () async {
                      final owner = store.owner;
                      final result = await NChatRoutes.push<List<String>>(
                        context,
                        VisibilityContacts(title: e.value, initial: contacts),
                      );
                      if (result == null ||
                          !context.mounted ||
                          store.owner != owner)
                        return;
                      if (setEquals(result.toSet(), contacts.toSet())) return;
                      if (!setEquals(contacts.toSet(), store.list(e.key).toSet())) {
                        AppNotification.warning(l.nciChanged);
                        return;
                      }
                      final other = switch (e.key) {
                        'alwaysAllow' => 'neverAllow',
                        'neverAllow' => 'alwaysAllow',
                        _ => null,
                      };
                      await applySettings(context, {
                        e.key: result,
                        if (other != null)
                          other: store
                              .list(other)
                              .toSet()
                              .difference(result.toSet())
                              .toList(),
                      });
                    },
                  );
                },
              ),
            NChatSettingsRow(
              icon: AppIcons.userBlock01,
              label: l.friendsBlocked,
              onTap: () => showBlockedAccounts(context),
            ),
          ],
        ),
      ],
    );
  }
}
