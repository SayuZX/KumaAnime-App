import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/groups/space_media.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

import 'repository.dart';

class ProfileMutualFriends extends StatelessWidget {
  const ProfileMutualFriends({
    super.key,
    required this.repo,
    required this.revision,
  });
  final ProfileRepository repo;
  final Object? revision;

  @override
  Widget build(BuildContext context) => ProfileFeed(
    repo: repo,
    revision: revision,
    action: 'mutual',
    builder: (context, items, footer, refresh) => SliverList.builder(
      itemCount: items.length + 1,
      itemBuilder: (context, index) {
        if (index == items.length)
          return footer ??
              (items.isEmpty
                  ? Text(AppLocalizations.of(context).friendsMutualEmpty)
                  : const SizedBox.shrink());
        final uid = items[index]['id'] as String;
        return _MutualContact(key: ValueKey(uid), uid: uid);
      },
    ),
  );
}

class _MutualContact extends StatefulWidget {
  const _MutualContact({super.key, required this.uid});
  final String uid;
  @override
  State<_MutualContact> createState() => _MutualContactState();
}

class _MutualContactState extends State<_MutualContact> {
  late final _profile = SocialService.instance.watchUserProfile(widget.uid);
  @override
  Widget build(BuildContext context) => StreamBuilder<UserProfile?>(
    stream: _profile,
    builder: (context, snapshot) {
      final profile = snapshot.data;
      if (profile == null)
        return snapshot.connectionState == ConnectionState.waiting
            ? const LinearProgressIndicator()
            : const SizedBox.shrink();
      return ListTile(
        leading: FluentAvatar(
          userId: widget.uid,
          avatar: profile.avatar,
          name: profile.resolvedName,
        ),
        title: Text(profile.resolvedName),
        subtitle: profile.username.isEmpty
            ? null
            : Text('@${profile.username}'),
        trailing: const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
        onTap: () => NChatRoutes.push<void>(
          context,
          AndroidUserProfilePage(peerUid: widget.uid, peerInfo: const {}),
        ),
      );
    },
  );
}

class ProfileMutualGroups extends StatefulWidget {
  const ProfileMutualGroups({super.key, required this.repo});
  final ProfileRepository repo;
  @override
  State<ProfileMutualGroups> createState() => _ProfileMutualGroupsState();
}

class _ProfileMutualGroupsState extends State<ProfileMutualGroups> {
  late final _rooms = ChatService.instance.watchConversations();
  @override
  Widget build(BuildContext context) => StreamBuilder<List<Conversation>>(
    stream: _rooms,
    builder: (context, snap) {
      if (snap.hasError)
        return SliverToBoxAdapter(
          child: Text(profileFailure(context, snap.error)),
        );
      if (!snap.hasData)
        return const SliverToBoxAdapter(child: Center(child: AppLoading()));
      final rooms = snap.requireData
          .where(
            (r) =>
                (r.kind == 'group' ||
                    r.kind == 'channel' ||
                    r.kind == 'community') &&
                r.participants.contains(widget.repo.viewer) &&
                r.participants.contains(widget.repo.uid),
          )
          .toList(growable: false);
      if (rooms.isEmpty)
        return SliverToBoxAdapter(
          child: Text(AppLocalizations.of(context).spNoGroups),
        );
      return SliverList.builder(
        itemCount: rooms.length,
        itemBuilder: (context, index) {
          final room = rooms[index];
          return ListTile(
            leading: FluentAvatar(name: room.name, avatar: room.avatar),
            title: Text(room.name),
            trailing: const AppIcon(
              AppIcons.arrowRight01,
              size: AppIconSize.sm,
            ),
            onTap: () => NChatRoutes.push<void>(
              context,
              AndroidChatRoomPage(
                conversationId: room.id,
                kind: nchatKindFrom(room.kind),
                peerInfo: {'nickname': room.name, 'avatar': room.avatar},
              ),
            ),
          );
        },
      );
    },
  );
}

class ProfileSharedMedia extends StatefulWidget {
  const ProfileSharedMedia({super.key, required this.repo});
  final ProfileRepository repo;
  @override
  State<ProfileSharedMedia> createState() => _ProfileSharedMediaState();
}

class _ProfileSharedMediaState extends State<ProfileSharedMedia> {
  final _chat = ChatService.instance;
  late final _room = _chat.watchConversation(
    _chat.conversationIdWith(widget.repo.uid),
  );
  @override
  Widget build(BuildContext context) => StreamBuilder<Conversation?>(
    stream: _room,
    builder: (context, snap) {
      if (snap.hasError)
        return SliverToBoxAdapter(
          child: Text(profileFailure(context, snap.error)),
        );
      if (snap.connectionState == ConnectionState.waiting)
        return const SliverToBoxAdapter(child: Center(child: AppLoading()));
      final room = snap.data;
      return room == null
          ? SliverToBoxAdapter(
              child: Text(AppLocalizations.of(context).spNoMedia),
            )
          : SpaceMedia(room: room);
    },
  );
}
