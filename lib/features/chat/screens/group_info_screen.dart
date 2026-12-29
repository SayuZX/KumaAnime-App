import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/group_details.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/info_scaffold.dart';
import 'package:kumaanime/features/nchat/communities/space_board.dart';
import 'package:kumaanime/features/nchat/groups/posting_settings.dart';
import 'package:kumaanime/features/nchat/invitations/space_invites.dart';
import 'package:kumaanime/features/nchat/members/add_members.dart';
import 'package:kumaanime/features/nchat/members/space_members.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/moderation/space_activity.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/features/nchat/widgets/space_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCommunitySettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

class AndroidGroupInfoPage extends StatelessWidget {
  const AndroidGroupInfoPage({
    super.key,
    required this.conversation,
    this.onMessage,
    this.initialOnline,
  });
  final Conversation conversation;
  final int? initialOnline;
  final VoidCallback? onMessage;

  @override
  Widget build(BuildContext context) => LiveSpace(
    key: ValueKey(conversation.id),
    initial: conversation,
    builder: (_, room) => _GroupInfo(
      room: room,
      onMessage: onMessage,
      initialOnline: initialOnline,
    ),
  );
}

class _GroupInfo extends StatefulWidget {
  const _GroupInfo({required this.room, this.onMessage, this.initialOnline});
  final int? initialOnline;
  final Conversation room;
  final VoidCallback? onMessage;

  @override
  State<_GroupInfo> createState() => _GroupInfoState();
}

class _GroupInfoState extends State<_GroupInfo> {
  final _chat = ChatService.instance;
  final _search = TextEditingController();
  late final _online = ValueNotifier<int?>(widget.initialOnline);
  bool _searching = false;
  String _role = 'all';
  String _query = '';
  Conversation get _room => widget.room;
  String get _me => _chat.uid ?? '';
  bool get _regular => !_room.isClanChat && !_room.isDiscussion;
  bool get _editable =>
      _regular && _room.isAdmin(_me) && !_room.isRestricted(_me);

  @override
  void dispose() {
    _search.dispose();
    _online.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      _query = '';
      _role = 'all';
      _search.clear();
    });
  }

  Future<void> _board({bool pinned = false}) async {
    await NChatRoutes.push<void>(
      context,
      SpaceBoardPage(room: _room, showPinned: pinned),
    );
    if (mounted) setState(() {});
  }

  Future<void> _settings() async {
    final left = await NChatRoutes.push<bool>(
      context,
      AndroidCommunitySettingsPage(conversation: _room),
    );
    if (mounted && left == true) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final member = _room.participants.contains(_me);
    final title = _room.isClanChat
        ? loc.ncClanInfo
        : switch (_room.kind) {
            'channel' => loc.ncChannelInfo,
            'community' => loc.ncCommunityInfo,
            _ => loc.ncGroupInfo,
          };
    final roles = {
      'all': loc.msgFilterAll,
      if (_regular) ...{
        for (final role in ['owner', 'admin', 'moderator', 'member'])
          role: spaceRoleLabel(loc, role),
        if (_room.permits(_me, 'moderate')) 'restricted': loc.nciRestricted,
      },
    };
    final role = roles.containsKey(_role) ? _role : 'all';
    return NChatInfoScaffold(
      title: title,
      compactTitle: _room.name,
      room: _room,
      primaryTab: loc.ncMembers,
      actions: [
        if (_searching || _editable)
          AppIconButton(
            icon: _searching ? NovaIcons.close : AppIcons.settings01,
            color: context.appColors.accent,
            tooltip: _searching ? loc.ncCancel : loc.ncSettings,
            onPressed: _searching ? _toggleSearch : _settings,
          ),
      ],
      search: _searching
          ? AppSearchField(
              controller: _search,
              compact: true,
              hint: loc.ncSearchMembers,
              autofocus: true,
              debounce: AppAnimations.normal,
              margin: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              onChanged: (value) => setState(() => _query = value),
            )
          : null,
      header: NChatInfoHeader(
        room: _room,
        identity: _identity(loc),
        onMessage: widget.onMessage,
        actions: [
          if (!_room.isDiscussion &&
              (_room.kind == 'group' || _room.kind == 'community') &&
              _room.canPost(_me))
            NChatQuickAction(
              icon: AppIcons.call,
              label: loc.ncCall,
              onTap: () => CallRooms.open(context, conversationId: _room.id),
            ),
          if (_room.isClanChat)
            NChatQuickAction(
              icon: AppIcons.userGroup,
              label: loc.ncClan,
              onTap: () => AndroidClanDetailPage.open(context, _room.clanId),
            ),
          NChatQuickAction(
            icon: AppIcons.userMultiple,
            label: loc.ncSearchMembers,
            onTap: _toggleSearch,
          ),
        ],
        after: member ? GroupDetails(room: _room, board: _board) : null,
      ),
      additionalSettings: !member || !_regular
          ? null
          : NChatInfoSection(
              children: [
                if (_editable) ...[
                  NChatSettingsRow(
                    icon: AppIcons.edit02,
                    label: loc.ncKindSettingsTitle(context.kindLabel(_room)),
                    onTap: _settings,
                  ),
                  PostingSettings(room: _room),
                ],
                if (canAddFriend(_room, _me)) AddMembersTile(room: _room),
                if (!_room.isRestricted(_me) &&
                    (_room.visibility == 'public' ||
                        _room.permits(_me, 'invite')))
                  SpaceInviteRow(room: _room),
                NChatSettingsRow(
                  icon: AppIcons.award01,
                  label: loc.ncRoles,
                  onTap: () => NChatRoutes.push<void>(
                    context,
                    SpaceRolesPage(room: _room),
                  ),
                ),
                SpaceModerationRows(room: _room),
              ],
            ),
      slivers: [
        if (roles.length > 1)
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  for (final entry in roles.entries)
                    FluentChip(
                      label: entry.value,
                      selected: role == entry.key,
                      onTap: () => setState(() => _role = entry.key),
                    ),
                ],
              ),
            ),
          ),
        SpaceMembers(
          key: ValueKey(_room.id),
          room: _room,
          query: _query,
          role: role,
          online: _online,
        ),
      ],
    );
  }

  Widget _identity(AppLocalizations loc) {
    final count = _room.participants.length;
    final subscribers = _room.subscriberCount < count
        ? count
        : _room.subscriberCount;
    final line = [
      if (_regular) context.visibilityLabel(_room.visibility),
      _room.kind == 'channel'
          ? loc.ncSubscribers(
              NumberFormat.compact(locale: loc.localeName).format(subscribers),
            )
          : loc.ncMemberCount(
              NumberFormat.decimalPattern(loc.localeName).format(count),
            ),
    ].join(' · ');
    return Column(
      children: [
        SpaceIdentity(
          heroTag: 'nchat-room:${_room.id}',
          name: _room.name,
          avatar: _room.avatar,
          banner: _room.banner,
          theme: _room.theme,
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                _room.name,
                textAlign: TextAlign.center,
                style: context.appColors.typography.title,
              ),
            ),
            if (_room.verified) ...[
              const SizedBox(width: AppSpacing.xs),
              const NChatVerifiedBadge(size: AppSpacing.lg),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        ValueListenableBuilder<int?>(
          valueListenable: _online,
          builder: (_, online, _) => Text(
            online != null && _room.kind != 'channel' && _role == 'all'
                ? '$line · ${loc.ncOnlineCount('$online')}'
                : line,
            textAlign: TextAlign.center,
            style: NChatText.helper,
          ),
        ),
      ],
    );
  }
}
