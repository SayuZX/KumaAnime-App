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
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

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
                  ? NovaFeedback(
                      message: AppLocalizations.of(context).friendsMutualEmpty,
                      icon: AppIcons.userGroup,
                    )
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
  late Stream<UserProfile?> _profile = SocialService.instance.watchUserProfile(
    widget.uid,
  );
  final _avatarTag = Object();
  @override
  Widget build(BuildContext context) => StreamBuilder<UserProfile?>(
    stream: _profile,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _readError(context, snapshot.error, () {
          setState(
            () =>
                _profile = SocialService.instance.watchUserProfile(widget.uid),
          );
        });
      }
      final profile = snapshot.data;
      if (profile == null)
        return snapshot.connectionState == ConnectionState.waiting
            ? const LinearProgressIndicator()
            : const SizedBox.shrink();
      final avatar = FluentAvatar(
        userId: widget.uid,
        avatar: profile.avatar,
        name: profile.resolvedName,
        frameId: profile.avatarFrameId,
        decorationId: profile.avatarDecorationId,
        inChat: true,
      );
      final reduced = AppAnimations.disabled(context);
      return FluentTile(
        leading: reduced ? avatar : Hero(tag: _avatarTag, child: avatar),
        title: profile.resolvedName,
        titleBuilder: (title) => NovaIdentityName(uid: widget.uid, child: title),
        description: profile.username.isEmpty ? null : '@${profile.username}',
        trailing: const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
        onTap: () => NChatRoutes.push<void>(
          context,
          AndroidUserProfilePage(
            peerUid: widget.uid,
            peerInfo: const {},
            heroTag: reduced ? null : _avatarTag,
          ),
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
  late Stream<List<Conversation>> _rooms = ChatService.instance
      .watchConversations();
  @override
  Widget build(BuildContext context) => StreamBuilder<List<Conversation>>(
    stream: _rooms,
    builder: (context, snap) {
      if (snap.hasError)
        return SliverToBoxAdapter(
          child: _readError(context, snap.error, () {
            setState(() => _rooms = ChatService.instance.watchConversations());
          }),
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
          child: NovaFeedback(
            message: AppLocalizations.of(context).spNoGroups,
            icon: AppIcons.userGroup,
          ),
        );
      return SliverList.builder(
        itemCount: rooms.length,
        itemBuilder: (context, index) {
          final room = rooms[index];
          return FluentTile(
            leading: FluentAvatar(name: room.name, avatar: room.avatar),
            title: room.name,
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
  late Stream<Conversation?> _room = _chat.watchConversation(
    _chat.conversationIdWith(widget.repo.uid),
  );
  @override
  Widget build(BuildContext context) => StreamBuilder<Conversation?>(
    stream: _room,
    builder: (context, snap) {
      if (snap.hasError)
        return SliverToBoxAdapter(
          child: _readError(context, snap.error, () {
            setState(
              () => _room = _chat.watchConversation(
                _chat.conversationIdWith(widget.repo.uid),
              ),
            );
          }),
        );
      if (snap.connectionState == ConnectionState.waiting)
        return const SliverToBoxAdapter(child: Center(child: AppLoading()));
      final room = snap.data;
      return room == null
          ? SliverToBoxAdapter(
              child: NovaFeedback(
                message: AppLocalizations.of(context).spNoMedia,
                icon: AppIcons.image01,
              ),
            )
          : SpaceMedia(room: room);
    },
  );
}

Widget _readError(BuildContext context, Object? error, VoidCallback retry) =>
    NovaFeedback(
      compact: true,
      message: profileReadFailure(context, error),
      actionLabel: AppLocalizations.of(context).retry,
      onAction: retry,
      error: true,
    );
