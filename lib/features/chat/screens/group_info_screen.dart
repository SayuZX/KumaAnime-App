import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/group_details.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/info_scaffold.dart';
import 'package:kumaanime/features/nchat/communities/space_board.dart';
import 'package:kumaanime/features/nchat/groups/posting_settings.dart';
import 'package:kumaanime/features/nchat/groups/space_media.dart';
import 'package:kumaanime/features/nchat/invitations/space_invites.dart';
import 'package:kumaanime/features/nchat/members/add_members.dart';
import 'package:kumaanime/features/nchat/members/space_members.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/moderation/space_activity.dart';
import 'package:kumaanime/features/nchat/repositories/board_reads.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCommunitySettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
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
  late final _detailsRoom = ValueNotifier<Conversation>(_room);
  ModalRoute<dynamic>? _detailsRoute;
  String _role = 'all';
  String _query = '';
  Conversation get _room => widget.room;
  String get _me => _chat.uid ?? '';
  bool get _regular => !_room.isClanChat && !_room.isDiscussion;
  bool get _editable =>
      _regular && _room.isAdmin(_me) && !_room.isRestricted(_me);

  @override
  void didUpdateWidget(_GroupInfo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_detailsRoute != null && oldWidget.room != _room) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _detailsRoom.value = _room;
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _online.dispose();
    final route = _detailsRoute;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    _detailsRoom.dispose();
    super.dispose();
  }

  Future<void> _details() async {
    _detailsRoom.value = _room;
    final selected = await AppBottomSheet.show<String>(
      context,
      title: AppLocalizations.of(context).navMore,
      child: ValueListenableBuilder<Conversation>(
        valueListenable: _detailsRoom,
        builder: (sheet, room, _) {
          if (!mounted) return const SizedBox.shrink();
          _detailsRoute = ModalRoute.of(sheet);
          final loc = AppLocalizations.of(sheet);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (room.isClanChat)
                FluentNavTile(
                  icon: AppIcons.userGroup,
                  title: loc.ncClan,
                  description: room.name,
                  onTap: () => Navigator.pop(sheet, 'clan'),
                ),
              if (_editable)
                FluentNavTile(
                  icon: AppIcons.settings01,
                  title: loc.ncKindSettingsTitle(sheet.kindLabel(room)),
                  onTap: () => Navigator.pop(sheet, 'settings'),
                ),
              GroupDetails(
                room: room,
                board: ({bool pinned = false}) async =>
                    Navigator.pop(sheet, pinned ? 'pinned' : 'board'),
              ),
            ],
          );
        },
      ),
    );
    _detailsRoute = null;
    if (!mounted || !_room.participants.contains(_me)) return;
    switch (selected) {
      case 'clan' when _room.isClanChat:
        await AndroidClanDetailPage.open(context, _room.clanId);
      case 'settings' when _editable:
        await _settings();
      case 'board' || 'pinned':
        await _board(pinned: selected == 'pinned');
    }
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
    final unseen =
        !_room.isDiscussion &&
        !_chat.muted.contains(_room.id) &&
        BoardReads.unseen(_me, _room.id, _room.lastBoardAt);
    return NChatInfoScaffold(
      title: title,
      compactTitle: _room.name,
      room: _room,
      primaryTab: loc.ncMembers,
      media: SpaceMedia(
        room: _room,
        onJump: (id) => Navigator.pop<String>(context, id),
      ),
      actions: [
        if (member && (!_room.isDiscussion || hasSpaceDetails(_room)))
          Badge(
            isLabelVisible: unseen,
            backgroundColor: context.appColors.accent,
            alignment: AlignmentDirectional.topEnd,
            offset: const Offset(-AppSpacing.sm, AppSpacing.sm),
            child: AppIconButton(
              icon: AppIcons.moreHorizontal,
              tooltip: unseen ? '${loc.navMore} · ${loc.nciNew}' : loc.navMore,
              onPressed: _details,
            ),
          ),
      ],
      header: NovaGroupHeader(
        room: _room,
        online: _online,
        onMessage: widget.onMessage,
        onCall:
            !_room.isDiscussion &&
                (_room.kind == 'group' || _room.kind == 'community') &&
                _room.canPost(_me)
            ? () => CallRooms.open(context, conversationId: _room.id)
            : null,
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
        SliverToBoxAdapter(
          child: NovaMemberSearch(
            controller: _search,
            roles: roles,
            role: role,
            onRole: (value) => setState(() => _role = value),
            onChanged: (value) => setState(() => _query = value),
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
}
