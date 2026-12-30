import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

bool canAddFriend(Conversation room, String me) =>
    room.kind == 'group' &&
    !room.isClanChat &&
    !room.isDiscussion &&
    !room.verification &&
    room.rules.isEmpty &&
    room.isAdmin(me) &&
    !room.isRestricted(me);

class AddMembersTile extends StatelessWidget {
  const AddMembersTile({super.key, required this.room});
  final Conversation room;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return NChatSettingsRow(
      icon: AppIcons.userAdd01,
      label: loc.ncAddMembers,
      onTap: () => NChatRoutes.push<void>(
        context,
        LiveSpace(
          initial: room,
          builder: (_, current) => _Friends(room: current),
        ),
      ),
    );
  }
}

class _Friends extends StatefulWidget {
  const _Friends({required this.room});
  final Conversation room;
  @override
  State<_Friends> createState() => _FriendsState();
}

class _FriendsState extends State<_Friends> {
  static const _page = 30;
  int _limit = _page;
  late Stream<FriendWindow> _stream = _watch();
  final _owner = ChatService.instance.uid ?? '';
  final _pending = <String>{};
  Stream<FriendWindow> _watch() => SocialService.instance.watchFriends(
    status: 'accepted',
    limit: _limit + 1,
  );

  Future<void> _add(FriendEntry friend) async {
    if (_pending.contains(friend.uid)) return;
    final loc = AppLocalizations.of(context);
    final accepted = await AppDialog.confirm(
      context,
      title: loc.ncAddMembers,
      body: loc.nciAddConfirm(friend.nickname, widget.room.name),
      confirmLabel: loc.ncAddMembers,
    );
    if (!mounted ||
        !accepted ||
        _owner != ChatService.instance.uid ||
        !canAddFriend(widget.room, _owner))
      return;
    setState(() => _pending.add(friend.uid));
    final added = await applySpaceAction(
      context,
      widget.room,
      'add',
      data: {'target': friend.uid},
    );
    if (!added && mounted) setState(() => _pending.remove(friend.uid));
  }

  @override
  void didUpdateWidget(_Friends oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pending.removeAll(widget.room.participants);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: NChatSettingsBar(title: loc.ncAddMembers, showSave: false),
      backgroundColor: context.appColors.background,
      body: SpaceBody(
        child: !canAddFriend(widget.room, _owner)
            ? Center(child: Text(loc.nciInviteInstead))
            : StreamBuilder<FriendWindow>(
                stream: _stream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: AppButton.text(
                        label: loc.retry,
                        onPressed: () => setState(() => _stream = _watch()),
                      ),
                    );
                  }
                  final friends = snapshot.data?.items;
                  if (friends == null) return const Center(child: AppLoading());
                  final members = widget.room.participants.toSet();
                  final visible = friends
                      .take(_limit)
                      .where((friend) => !members.contains(friend.uid))
                      .toList(growable: false);
                  final more = friends.length > _limit;
                  return ListView.builder(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    itemCount: visible.length + 1,
                    itemBuilder: (_, i) {
                      if (i == visible.length) {
                        if (more) {
                          return AppButton.text(
                            label: loc.loadMore,
                            onPressed: () => setState(() {
                              _limit += _page;
                              _stream = _watch();
                            }),
                          );
                        }
                        return visible.isEmpty
                            ? Text(
                                loc.nciInviteInstead,
                                style: NChatText.helper,
                              )
                            : const SizedBox.shrink();
                      }
                      final friend = visible[i];
                      final sending = _pending.contains(friend.uid);
                      return NovaNameplate(
                        uid: friend.uid,
                        inChat: false,
                        child: FluentTile(
                          title: friend.nickname,
                          titleBuilder: (title) => NovaIdentityName(uid: friend.uid, child: title),
                          description: friend.username.isNotEmpty
                              ? '@${friend.username}'
                              : friend.uid,
                          leading: NChatSettingsPhoto(
                            name: friend.nickname,
                            url: friend.avatar,
                            userId: friend.uid,
                            size: AppSpacing.buttonCompact,
                          ),
                          trailing: sending
                              ? const AppLoading()
                              : AppIcon(
                                  AppIcons.userAdd01,
                                  color: context.appColors.accent,
                                ),
                          onTap: sending ? null : () => _add(friend),
                        ),
                      );
                    },
                  );
                },
              ),
      ),
    );
  }
}
