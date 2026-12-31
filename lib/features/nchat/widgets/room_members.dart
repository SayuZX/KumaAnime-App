import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/clanModels.dart' show ClanMemberRole;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/models/mention.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart'
    show spaceBaseRole, spaceRoleLabel;
import 'package:kumaanime/l10n/generated/app_localizations.dart';

extension RoomAccess on Conversation {
  bool get isSpace =>
      !isDiscussion &&
      (kind == 'group' ||
          kind == 'community' ||
          kind == 'channel' ||
          isClanChat) &&
      kind != 'direct' &&
      kind != 'support';

  bool canPostInRoom(String uid) => canPost(uid);

  bool canPinInRoom(String uid) =>
      participants.contains(uid) &&
      !isRestricted(uid) &&
      (kind == 'direct' || isDiscussion || (isSpace && permits(uid, 'pin')));
}

/// The account badges come from the user card, never a sender-provided message.
/// Room-level styling and permissions always follow the current membership.
class RoomSender {
  const RoomSender(this.card, this.label, this.badge, this.color, {this.clanRole});

  final Map<String, String> card;
  final String label;
  final String badge;
  final int? color;
  final ClanMemberRole? clanRole;

  const RoomSender.direct(Map<String, String> card) : this(card, '', '', null);

  factory RoomSender.resolve(
    Conversation room,
    String uid,
    Map<String, String> card,
    AppLocalizations loc,
  ) {
    if (!room.participants.contains(uid)) {
      return const RoomSender({}, '', '', null);
    }
    if (room.kind == 'direct' && !room.isClanChat) {
      return RoomSender.direct(card);
    }
    final role = room.customRoles[room.memberRoles[uid]];
    final hex = role?['color']?.toString() ?? '';
    final color = hex.length == 6 ? int.tryParse('ff$hex', radix: 16) : null;
    final name = role?['name']?.toString().trim() ?? '';
    final tag = room.roleNames[uid]?.trim() ?? '';
    final base = spaceBaseRole(room, uid);
    final label = name.isNotEmpty
        ? name
        : tag.isNotEmpty
        ? tag
        : base == 'member'
        ? ''
        : spaceRoleLabel(loc, base);
    return RoomSender(
      card,
      label,
      role?['badge']?.toString().trim() ?? '',
      color,
      clanRole: room.isClanChat && card['clanId'] == room.clanId
          ? ClanMemberRole.tryParse(card['clanRole'])
          : null,
    );
  }
}

typedef _Cards = Map<String, Map<String, String>>;

/// One batched subscription per `in` window while the room is visible.
/// Heartbeats only update the header, not message rows or mention suggestions.
class RoomMembers {
  RoomMembers(this._watch);

  final Stream<_Cards> Function(List<String>) _watch;
  final _subscriptions = <int, StreamSubscription<_Cards>>{};
  final _batches = <int, List<String>>{};
  final _until = <String, DateTime>{};
  final _cards = <String, Map<String, String>>{};
  final directory = ValueNotifier(MentionDirectory.empty);
  final online = ValueNotifier(0);
  Timer? _expiry;
  List<String> _ids = const [];
  bool _active = false;

  Map<String, String>? operator [](String uid) => _cards[uid];

  void sync(List<String> participants, {required bool active}) {
    final changed = !const ListEquality<String>().equals(participants, _ids);
    if (!changed && active == _active) return;
    _active = active;
    _ids = participants;
    if (changed) {
      final current = participants.toSet();
      final previous = _cards.length;
      _cards.removeWhere((id, _) => !current.contains(id));
      _until.removeWhere((id, _) => !current.contains(id));
      if (_cards.length != previous) _publish();
    }
    final batches = active
        ? participants
              .where(SocialService.validProfileUid)
              .toSet()
              .toList()
              .slices(30)
              .toList()
        : const <List<String>>[];
    for (final index in _batches.keys.toList()) {
      if (index < batches.length &&
          const ListEquality<String>().equals(batches[index], _batches[index]))
        continue;
      _batches.remove(index);
      _subscriptions.remove(index)?.cancel();
    }
    for (final (index, ids) in batches.indexed) {
      if (_batches.containsKey(index)) continue;
      _batches[index] = ids;
      _subscriptions[index] = _watch(ids).listen(
        (cards) {
          if (!identical(_batches[index], ids)) return;
          var dirty = false;
          for (final uid in ids) {
            final card = cards[uid];
            final until = DateTime.tryParse(card?['onlineUntil'] ?? '');
            if (until != null) {
              _until[uid] = until;
            } else {
              _until.remove(uid);
            }
            if (card == null) {
              if (_cards.remove(uid) != null) dirty = true;
              continue;
            }
            final previous = _cards[uid];
            if (previous == null ||
                previous.keys.any((key) => key != 'onlineUntil' && key != 'online' && !card.containsKey(key)) ||
                card.entries.any(
                  (entry) =>
                      entry.key != 'onlineUntil' &&
                      entry.key != 'online' &&
                      previous[entry.key] != entry.value,
                ))
              dirty = true;
            _cards[uid] = card;
          }
          if (dirty) _publish();
          _scheduleExpiry();
        },
        onError: (Object error) {
          if (!identical(_batches[index], ids)) return;
          Logs.messages.log('Room members unavailable: ${error.runtimeType}');
          final denied = error is FirebaseException &&
              const {'permission-denied', 'unauthenticated'}.contains(error.code);
          for (final id in ids) {
            _until.remove(id);
            if (denied) _cards.remove(id);
          }
          if (denied) _publish();
          _scheduleExpiry();
        },
      );
    }
    _scheduleExpiry();
  }

  void _publish() =>
      directory.value = MentionDirectory(Map.unmodifiable(_cards));

  void _scheduleExpiry() {
    _expiry?.cancel();
    if (!_active) return;
    final now = DateTime.now();
    DateTime? next;
    _until.removeWhere((_, end) => !end.isAfter(now));
    for (final end in _until.values) {
      if (next == null || end.isBefore(next)) next = end;
    }
    online.value = _until.length;
    if (next != null) _expiry = Timer(next.difference(now), _scheduleExpiry);
  }

  void dispose() {
    _expiry?.cancel();
    _batches.clear();
    for (final sub in _subscriptions.values) {
      sub.cancel();
    }
    directory.dispose();
    online.dispose();
  }
}
