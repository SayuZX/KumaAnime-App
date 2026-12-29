import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/invitations/space_link.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum InboxSpace {
  chats,
  groups,
  communities,
  clans;

  static InboxSpace of(Conversation room) {
    if (room.isClanChat) return clans;
    return switch (room.kind) {
      'group' => groups,
      'community' => communities,
      _ => chats,
    };
  }

  String? get discoveryKind => switch (this) {
    groups => 'group',
    communities => 'community',
    _ => null,
  };

  String label(AppLocalizations loc) => switch (this) {
    chats => loc.ncTabChats,
    groups => loc.novaInboxGroups,
    communities => loc.homeCommunities,
    clans => loc.homeClans,
  };
}

typedef InboxIndicator = ({int unread, bool board});

/// A private invite must never be passed to public user or room search.
bool isChatInviteQuery(String value) {
  final raw = value.trim();
  return _invite.hasMatch(raw) ||
      (raw.length >= 32 && SpaceLink.parse(raw)?.isPrivate == true);
}

final _invite = RegExp(
  r'^(?:(?:https?://)?n\.chat/|kumaanime://(?:join|chat)(?:/|\?)|/?private/)',
  caseSensitive: false,
);
