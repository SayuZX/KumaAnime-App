import 'dart:async';

import 'package:collection/collection.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/clanModels.dart' show ClanMemberRole;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/moderation/space_actions.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart' show clanRoleLabel;
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

class NovaMemberSearch extends StatelessWidget {
  const NovaMemberSearch({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.roles,
    required this.role,
    required this.onRole,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged, onRole;
  final Map<String, String> roles;
  final String role;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final filtered = role != 'all';
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        vertical: AppSpacing.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AppSearchField(
                  controller: controller,
                  compact: true,
                  hint: loc.ncSearchMembers,
                  scrollPadding: EdgeInsets.only(
                    top: AppSpacing.touchTarget + AppSpacing.lg,
                    bottom:
                        AppSpacing.touchTarget +
                        MediaQuery.textScalerOf(context).scale(48),
                  ),
                  debounce: AppAnimations.normal,
                  margin: EdgeInsets.zero,
                  onChanged: onChanged,
                ),
              ),
              if (roles.length > 1) ...[
                const SizedBox(width: AppSpacing.xs),
                AppIconButton(
                  icon: AppIcons.filterHorizontal,
                  tooltip: '${loc.ncRoles} · ${roles[role]}',
                  isSelected: filtered,
                  tonal: filtered,
                  onPressed: () async {
                    final selected = await AppBottomSheet.choose<String>(
                      context,
                      title: loc.ncRoles,
                      choices: roles,
                      selected: role,
                    );
                    if (context.mounted &&
                        selected != null &&
                        selected != role) {
                      onRole(selected);
                    }
                  },
                ),
              ],
            ],
          ),
          if (filtered)
            InputChip(
              label: Text(roles[role]!, overflow: TextOverflow.ellipsis),
              onDeleted: () => onRole('all'),
            ),
        ],
      ),
    );
  }
}

class NovaMemberTile extends StatefulWidget {
  const NovaMemberTile({
    super.key,
    required this.member,
    required this.onTap,
    this.details,
    this.trailing,
    this.onLongPress,
    this.online,
    this.role = '',
    this.roleColor,
    this.roleDetails = '',
  });
  final Map<String, String> member;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? details;
  final Widget? trailing;
  final bool? online;
  final String role, roleDetails;
  final Color? roleColor;

  @override
  State<NovaMemberTile> createState() => _NovaMemberTileState();
}

class _NovaMemberTileState extends State<NovaMemberTile>
    with AutomaticKeepAliveClientMixin {
  bool _expanded = false;

  @override
  bool get wantKeepAlive => _expanded;

  @override
  void didUpdateWidget(NovaMemberTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expanded &&
        (oldWidget.member['uid'] != widget.member['uid'] ||
            widget.roleDetails.isEmpty)) {
      _expanded = false;
      updateKeepAlive();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final member = widget.member;
    final id = member['uid']!;
    final nickname = member['nickname']?.trim() ?? '';
    final name = nickname.isEmpty ? id : nickname;
    final handle = member['username']?.trim() ?? '';
    final clan = member['clanTag']?.trim() ?? '';
    final presence = switch (widget.online) {
      true => loc.msgOnline,
      false => loc.nchatAccountStatusOffline,
      null => '',
    };
    final canExpand = widget.roleDetails.isNotEmpty;
    final role = widget.role;
    final identity = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        MemberLabel(
          uid: id,
          name: name,
          verified: member['verified'] == 'true',
          clanTag: clan,
          subtitle: handle.isEmpty ? presence : '@$handle',
          level: int.tryParse(member['level'] ?? '') ?? 0,
        ),
        if (widget.details case final details? when details.isNotEmpty)
          Text(details, style: colors.typography.bodySub),
      ],
    );
    Widget roleBadge() => Semantics(
      expanded: canExpand ? _expanded : null,
      child: AppPressable(
        transparentSurface: true,
        onTap: !canExpand
            ? null
            : () {
                setState(() => _expanded = !_expanded);
                updateKeepAlive();
              },
        constraints: canExpand
            ? const BoxConstraints(
                minWidth: AppSpacing.touchTarget,
                minHeight: AppSpacing.touchTarget,
              )
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: AppSpacing.itemTight / 2,
              backgroundColor: widget.roleColor ?? colors.accent,
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                role,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: colors.typography.caption.copyWith(color: colors.text),
              ),
            ),
            if (canExpand)
              AppIcon(
                _expanded ? AppIcons.arrowUp01 : AppIcons.arrowDown01,
                color: colors.textSub,
                size: AppIconSize.xs,
              ),
          ],
        ),
      ),
    );
    return NovaNameplate(
      uid: id,
      inChat: false,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              AppSpacing.md,
              AppSpacing.sm,
              widget.trailing == null ? AppSpacing.md : 0,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Semantics(
                  label: handle.isEmpty || presence.isEmpty ? null : presence,
                  excludeSemantics: true,
                  child: FluentAvatar(
                    avatar: member['avatar'] ?? '',
                    name: name,
                    userId: id,
                    online: widget.online == true,
                    decorationId: member['decoration'] ?? '',
                    frameId: member['frame'] ?? '',
                    size: 40,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final em = MediaQuery.textScalerOf(context).scale(12);
                      final stacked =
                          constraints.maxWidth < em * 17 ||
                          role.characters.length > 12;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (role.isEmpty || stacked) ...[
                            identity,
                            if (role.isNotEmpty) roleBadge(),
                          ] else
                            Row(
                              children: [
                                Expanded(child: identity),
                                const SizedBox(width: AppSpacing.sm),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: constraints.maxWidth * .39,
                                  ),
                                  child: roleBadge(),
                                ),
                              ],
                            ),
                          if (canExpand)
                            AppAnimatedSize(
                              duration: NChatTokens.normal,
                              alignment: AlignmentDirectional.topStart,
                              child: _expanded
                                  ? Padding(
                                      padding: const EdgeInsets.only(
                                        top: AppSpacing.xs,
                                      ),
                                      child: Text(
                                        widget.roleDetails,
                                        style: colors.typography.bodySub,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (widget.trailing != null) widget.trailing!,
              ],
            ),
          ),
        ),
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
  final _failed = <String, Object>{};
  late List<String> _ids;
  int _limit = _pageSize;
  Timer? _clock;
  bool _active = false;
  bool _nextScheduled = false;
  String get _query {
    final text = widget.query.trim().toLowerCase();
    return text.startsWith('@') ? text.substring(1) : text;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = NChatPerformance.active(context);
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
        widget.role != 'all' &&
            widget.room != oldWidget.room &&
            _roleFilterChanged(oldWidget.room) ||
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
      if (_query.isEmpty) {
        while (_subscriptions.length * _pageSize > _limit) {
          unawaited(_subscriptions.removeLast().cancel());
        }
        for (final id in _ids.skip(_limit)) {
          _loaded.remove(id);
          _failed.remove(id);
          _cards.remove(id);
          _expires.remove(id);
        }
        _scheduleExpiry();
      }
      _subscribe();
    }
  }

  bool _roleFilterChanged(Conversation previous) {
    final room = widget.room;
    const deep = DeepCollectionEquality();
    if (widget.role == 'restricted') {
      return !deep.equals(room.restrictedUntil, previous.restrictedUntil) ||
          !deep.equals(room.mutedMembers, previous.mutedMembers);
    }
    return !deep.equals(room.admins, previous.admins) ||
        !deep.equals(room.moderators, previous.moderators);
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
            var changed = _failed.remove(batch.first) != null;
            final now = DateTime.now();
            for (final uid in batch) {
              final old = _cards[uid];
              final online = _expires.containsKey(uid);
              _expires.remove(uid);
              final member = cards[uid];
              if (member == null) {
                changed |= old != null || !_loaded.contains(uid);
                _cards.remove(uid);
                continue;
              }
              _cards[uid] = member;
              final expires = member['onlineUntil'];
              if (expires != null && expires.isNotEmpty) {
                final until = DateTime.tryParse(expires);
                if (until != null && until.isAfter(now)) _expires[uid] = until;
              }
              changed |= old == null || old.length != member.length ||
                  online != _expires.containsKey(uid) ||
                  member.keys.any((key) => key != 'onlineUntil' && member[key] != old[key]);
            }
            _loaded.addAll(batch);
            if (changed || _expires.values.any((until) => !until.isAfter(now))) {
              _expire();
            } else {
              _scheduleExpiry();
            }
          },
          onError: (Object error) {
            if (!mounted || ChatService.instance.uid != _me) return;
            _failed[batch.first] = error;
            if (error is FirebaseException &&
                const {'permission-denied', 'unauthenticated'}.contains(error.code)) {
              for (final uid in batch) {
                _cards.remove(uid);
                _expires.remove(uid);
                _loaded.remove(uid);
              }
              widget.online.value = null;
            }
            _expire();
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
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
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
      padding: EdgeInsets.symmetric(horizontal: gutter),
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
              return NovaErrorState(
                error: _failed.values.first,
                fallback: loc.ncChatSyncFailed,
                onRetry: () => setState(_reset),
                compact: true,
              );
            if (visible.isEmpty)
              return NovaFeedback(
                icon: AppIcons.userMultiple,
                message: query.isNotEmpty || _ids.isEmpty
                    ? loc.ncNoMembersFound
                    : loc.stateOfflineGenericSub,
                compact: true,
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
          final clanRole = room.isClanChat && member['clanId'] == room.clanId
              ? ClanMemberRole.tryParse(member['clanRole'])
              : null;
          final rawTag = clanRole != null && clanRole != ClanMemberRole.member
              ? clanRoleLabel(loc, clanRole)
              : room.roleNames[uid] ?? '';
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
          final details = room.mutedMembers.contains(uid)
              ? loc.nciRestricted
              : until != null && until.isAfter(DateTime.now())
              ? loc.nciUntil(
                  DateFormat.yMMMd(loc.localeName)
                      .add_jm()
                      .format(until.toLocal()),
                )
              : null;
          final roleDetails = label.isEmpty
              ? ''
              : [
                  if (custom != null || tag.isNotEmpty)
                    spaceRoleLabel(loc, role),
                  if (custom != null && tag.isNotEmpty) tag,
                  if (label.characters.length > 12) label,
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
            child: NovaMemberTile(
              member: member,
              details: details,
              online: _expires.containsKey(uid)
                  ? true
                  : member.containsKey('online')
                  ? false
                  : null,
              role: label,
              roleDetails: roleDetails,
              roleColor: label.isEmpty
                  ? null
                  : spaceColor(
                      custom?['color'] as String? ?? '',
                      nchatRoleColor(role),
                    ),
              trailing: manage
                  ? AppIconButton(
                      icon: AppIcons.moreHorizontal,
                      tooltip: loc.nciManage,
                      onPressed: menu,
                    )
                  : null,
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
