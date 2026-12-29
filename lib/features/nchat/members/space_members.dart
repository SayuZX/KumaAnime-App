import 'dart:async';

import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/moderation/space_actions.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

class NChatMemberTile extends StatelessWidget {
  const NChatMemberTile({
    super.key,
    required this.member,
    required this.onTap,
    this.details,
    this.trailing,
    this.onLongPress,
    this.badge,
  });
  final Widget? badge;
  final Map<String, String> member;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? details;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final id = member['uid']!;
    final name = member['nickname'] ?? id;
    return NovaNameplate(
      uid: id,
      child: FluentTile(
        leading: NChatSettingsPhoto(
          url: member['avatar'] ?? '',
          name: name,
          userId: id,
          size: 36,
        ),
        title: name,
        titleBuilder: (title) => Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            title,
            if (member['verified'] == 'true')
              const NChatVerifiedBadge(size: 14),
            if (member['clanTag']?.isNotEmpty == true)
              NChatClanTag(tag: member['clanTag']!),
            if (badge != null) badge!,
          ],
        ),
        description: details,
        trailing: trailing,
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

bool matchesSpaceMember(
  Conversation room,
  String uid,
  String role, {
  DateTime? at,
}) => switch (role) {
  'all' => true,
  'restricted' => room.isRestricted(uid, at: at),
  _ => spaceBaseRole(room, uid) == role,
};

class SpaceMembers extends StatefulWidget {
  const SpaceMembers({
    super.key,
    required this.room,
    required this.query,
    required this.online,
    this.role = 'all',
  });
  final Conversation room;
  final String query;
  final ValueNotifier<int?> online;
  final String role;

  @override
  State<SpaceMembers> createState() => _SpaceMembersState();
}

class _SpaceMembersState extends State<SpaceMembers> {
  static const _pageSize = 30;
  final _me = ChatService.instance.uid;
  final _cards = <String, Map<String, String>>{};
  final _expires = <String, DateTime>{};
  final _subscriptions =
      <StreamSubscription<Map<String, Map<String, String>>>>[];
  final _loaded = <String>{};
  final Set<String> _failed = {};
  late List<String> _ids;
  int _limit = _pageSize;
  Timer? _clock;
  bool _active = false;
  bool _nextScheduled = false;
  String get _query =>
      widget.query.trim().toLowerCase().replaceFirst(RegExp('^@'), '');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (_active == active) return;
    _active = active;
    if (active) {
      if (widget.role == 'restricted') {
        _reset();
      } else {
        final now = DateTime.now();
        _expires.removeWhere((_, until) => !until.isAfter(now));
        _subscribe();
        _scheduleExpiry();
      }
    } else {
      _cancel();
    }
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(SpaceMembers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.role != oldWidget.role ||
        widget.room.ownerId != oldWidget.room.ownerId ||
        widget.role != 'all' && widget.room != oldWidget.room ||
        !const ListEquality<String>().equals(
          widget.room.participants,
          oldWidget.room.participants,
        )) {
      if (widget.role != oldWidget.role) _limit = _pageSize;
      _reset();
      return;
    }
    if (oldWidget.room.restrictedUntil != widget.room.restrictedUntil)
      _scheduleExpiry();
    if (oldWidget.query != widget.query) {
      if (_query.isEmpty && _subscriptions.length * _pageSize > _limit) {
        _reset();
      } else {
        _subscribe();
      }
    }
  }

  void _cancel() {
    _clock?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  void _reset() {
    _cancel();
    _failed.clear();
    _loaded.clear();
    _expires.clear();
    _cards.clear();
    final room = widget.room;
    _ids =
        {
              if (room.participants.contains(room.ownerId)) room.ownerId,
              ...room.participants,
            }
            .where(
              (id) =>
                  SocialService.validProfileUid(id) &&
                  matchesSpaceMember(room, id, widget.role),
            )
            .toList();
    _subscribe();
    _scheduleExpiry();
  }

  void _subscribe() {
    if (_me == null || !_active) return;
    // Only a search needs the names of members past the visible page.
    final end = _query.isEmpty ? _limit.clamp(0, _ids.length) : _ids.length;
    for (
      var start = _subscriptions.length * _pageSize;
      start < end;
      start += _pageSize
    ) {
      final batch = _ids.sublist(start, (start + _pageSize).clamp(0, end));
      final stream = ChatService.instance.watchMemberCards(batch);
      _subscriptions.add(
        stream.listen(
          (cards) {
            if (!mounted || ChatService.instance.uid != _me) return;
            _failed.remove(batch.first);
            for (final uid in batch) {
              _expires.remove(uid);
              final member = cards[uid];
              if (member == null) {
                _cards.remove(uid);
                continue;
              }
              _cards[uid] = member;
              final expires = member['onlineUntil'];
              if (expires != null && expires.isNotEmpty) {
                final until = DateTime.tryParse(expires);
                if (until != null) _expires[uid] = until;
              }
            }
            _loaded.addAll(batch);
            _expire();
          },
          onError: (Object _) {
            if (mounted) setState(() => _failed.add(batch.first));
          },
        ),
      );
    }
  }

  void _expire() {
    _clock?.cancel();
    final now = DateTime.now();
    _expires.removeWhere((_, until) => !until.isAfter(now));
    if (widget.role == 'all' && _loaded.length == _ids.length) {
      widget.online.value = _expires.length;
    }
    _scheduleExpiry();
    setState(() {});
  }

  void _scheduleExpiry() {
    _clock?.cancel();
    final now = DateTime.now();
    if (!_active) return;
    final next = _expires.values
        .followedBy(widget.room.restrictedUntil.values)
        .where((until) => until.isAfter(now))
        .minOrNull;
    if (next == null) return;
    _clock = Timer(next.difference(now), () {
      if (widget.role == 'restricted') {
        setState(_reset);
      } else {
        _expire();
      }
    });
  }

  void _next(int expected) {
    if (!mounted ||
        !_active ||
        _query.isNotEmpty ||
        _limit != expected ||
        _limit >= _ids.length)
      return;
    setState(() {
      _limit += _pageSize;
      _subscribe();
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final room = widget.room;
    final query = _query;
    final end = query.isEmpty ? _limit.clamp(0, _ids.length) : _ids.length;
    final loading = _failed.isEmpty && _me != null && _loaded.length < end;
    final visible = _ids
        .take(end)
        .where((id) {
          if (!_loaded.contains(id)) return false;
          final user = _cards[id];
          return query.isEmpty ||
              id.toLowerCase().contains(query) ||
              (user?['nickname'] ?? '').toLowerCase().contains(query) ||
              (user?['username'] ?? '').toLowerCase().contains(query);
        })
        .toList(growable: false);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverList.builder(
        itemCount: visible.length + 1,
        itemBuilder: (context, index) {
          if (index == visible.length) {
            if (loading)
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: AppLoading()),
              );
            if (_failed.isNotEmpty)
              return AppButton.text(
                label: loc.retry,
                onPressed: () => setState(_reset),
              );
            if (visible.isEmpty)
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  query.isNotEmpty || _ids.isEmpty
                      ? loc.ncNoMembersFound
                      : loc.stateOfflineGenericSub,
                  textAlign: TextAlign.center,
                  style: NChatText.helper,
                ),
              );
            if (end < _ids.length) {
              if (!_nextScheduled) {
                _nextScheduled = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _nextScheduled = false;
                  _next(end);
                });
              }
              return AppButton.text(
                label: loc.loadMore,
                onPressed: () => _next(end),
              );
            }
            return const SizedBox.shrink();
          }
          final uid = visible[index];
          final member = _cards[uid] ?? {'uid': uid};
          final role = spaceBaseRole(room, uid);
          final rawTag = room.roleNames[uid] ?? '';
          final tag = rawTag.toLowerCase() == role ? '' : rawTag;
          final custom = room.customRoles[room.memberRoles[uid]];
          final label = custom == null
              ? tag.isNotEmpty
                    ? tag
                    : role == 'member'
                    ? ''
                    : spaceRoleLabel(loc, role)
              : customRoleLabel(custom);
          final until = room.restrictedUntil[uid];
          final manage = _me != null && canModerateMember(room, _me, uid);
          void menu() => spaceMemberMenu(context, room, member);
          final details = [
            if (room.mutedMembers.contains(uid))
              loc.nciRestricted
            else if (until != null && until.isAfter(DateTime.now()))
              loc.nciUntil(
                DateFormat.yMMMd(loc.localeName)
                    .add_jm()
                    .format(until.toLocal()),
              ),
            if (_expires.containsKey(uid))
              loc.msgOnline
            else if (member.containsKey('online'))
              loc.nchatAccountStatusOffline,
            if ((custom != null || tag.isNotEmpty) && role != 'member')
              spaceRoleLabel(loc, role),
            if (custom != null && tag.isNotEmpty) tag,
            if (member['username']?.isNotEmpty == true)
              '@${member['username']}',
          ].join(' · ');
          const radius = Radius.circular(AppRadius.md);
          return Material(
            key: ValueKey(uid),
            color: context.appColors.layer,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? radius : Radius.zero,
              bottom: index == visible.length - 1 ? radius : Radius.zero,
            ),
            child: NChatMemberTile(
              member: member,
              details: details,
              trailing: manage
                  ? AppIconButton(
                      icon: AppIcons.moreHorizontal,
                      tooltip: loc.nciManage,
                      onPressed: menu,
                    )
                  : null,
              badge: label.isEmpty
                  ? null
                  : NChatRoleChip(
                      label: label,
                      color: spaceColor(
                        custom?['color'] as String? ?? '',
                        nchatRoleColor(role),
                      ),
                    ),
              onTap: () => AndroidUserProfileSheet.show(
                context,
                peerUid: uid,
                peerInfo: member,
              ),
              onLongPress: menu,
            ),
          );
        },
      ),
    );
  }
}
