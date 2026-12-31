import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCatalogSharePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class NChatAttachmentMenu extends StatelessWidget {
  const NChatAttachmentMenu({super.key});

  static Future<NChatShareData?> choose(BuildContext context, {NChatShareKind? kind}) async {
    final loc = AppLocalizations.of(context);
    final choice = kind ?? await AppBottomSheet.show<NChatShareKind>(
      context,
      title: loc.roomShare,
      child: const NChatAttachmentMenu(),
    );
    if (!context.mounted || choice == null) return null;
    if (choice == NChatShareKind.anime)
      return AndroidCatalogSharePage.open(context);
    if (choice == NChatShareKind.episode) {
      final show = await AndroidCatalogSharePage.open(
        context,
        discussion: true,
      );
      if (show == null || !context.mounted) return null;
      final episode = await AppDialog.input(
        context,
        title: show.title,
        hint: loc.roomEpisode,
        confirmLabel: loc.roomShare,
      );
      if (episode == null || episode.trim().isEmpty) return null;
      return NChatShareData(
        kind: show.isAnime ? choice : NChatShareKind.film,
        refId: show.refId,
        title: show.title,
        poster: show.poster,
        source: show.source,
        subtitle: '${loc.roomEpisode} ${episode.trim()}',
        series: true,
      );
    }
    if (choice == NChatShareKind.profile ||
        choice == NChatShareKind.community) {
      final rooms = await ChatService.instance.cachedConversations();
      if (!context.mounted) return null;
      final choices = <NChatShareData>[];
      if (choice == NChatShareKind.profile) {
        final me = ChatService.instance.uid;
        if (me == null) return null;
        final users =
            rooms
                .where((room) => room.kind == 'direct')
                .map((room) => room.otherParticipant(me))
                .where((id) => !ChatService.instance.blocked.contains(id))
                .toSet()
              ..add(me);
        final profiles = await ChatService.instance.memberInfos(users.toList());
        if (!context.mounted || me != ChatService.instance.uid) return null;
        for (final profile in profiles) {
          final id = profile['uid'];
          final title = profile['nickname'];
          if (id == null || title == null || title.isEmpty) continue;
          choices.add(
            NChatShareData(
              kind: choice,
              refId: id,
              title: title,
              subtitle: profile['username'] ?? '',
              poster: profile['avatar'] ?? '',
            ),
          );
        }
      } else {
        for (final room in rooms) {
          if (room.visibility != 'public' ||
              room.publicSlug.isEmpty ||
              room.name.isEmpty)
            continue;
          choices.add(
            NChatShareData(
              kind: choice,
              refId: room.publicSlug,
              title: room.name,
              subtitle: room.description,
              poster: room.avatar,
            ),
          );
        }
      }
      if (!context.mounted) return null;
      if (choices.isEmpty) {
        AppNotification.info(loc.ncNoResults);
        return null;
      }
      return AppBottomSheet.show<NChatShareData>(
        context,
        title: loc.roomShare,
        scrollable: false,
        heightFactor: .65,
        child: ListView.builder(
          itemCount: choices.length,
          itemBuilder: (context, index) {
            final item = choices[index];
            return ListTile(
              leading: item.kind == NChatShareKind.profile
                  ? FluentAvatar(
                      userId: item.refId,
                      avatar: item.poster,
                      name: item.title,
                      size: AppSpacing.buttonCompact,
                      inChat: true,
                    )
                  : null,
              title: Text(item.title),
              subtitle: item.subtitle.isEmpty
                  ? null
                  : Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => Navigator.pop(context, item),
            );
          },
        ),
      );
    }
    final label = choice == NChatShareKind.song
        ? loc.roomSong
        : loc.roomPlaylist;
    final link = await AppDialog.input(
      context,
      title: label,
      hint: loc.roomMediaLink,
      confirmLabel: loc.roomShare,
    );
    if (!context.mounted || link == null) return null;
    final uri = Uri.tryParse(link.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      AppNotification.warning(loc.ncInviteInvalid);
      return null;
    }
    final title = await AppDialog.input(
      context,
      title: label,
      hint: loc.roomMediaTitle,
      confirmLabel: loc.roomShare,
    );
    if (title == null || title.trim().isEmpty) return null;
    return NChatShareData(
      kind: choice,
      refId: uri.toString(),
      title: title.trim(),
      subtitle: uri.host,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (kind, icon, title) in [
          (NChatShareKind.anime, AppIcons.film01, loc.roomCatalog),
          (NChatShareKind.episode, AppIcons.playCircle, loc.roomEpisode),
          (NChatShareKind.song, AppIcons.audioWave01, loc.roomSong),
          (NChatShareKind.playlist, AppIcons.listView, loc.roomPlaylist),
          (NChatShareKind.profile, AppIcons.userCircle, loc.ncProfile),
          (NChatShareKind.community, AppIcons.userGroup, loc.ncCommunityInfo),
        ])
          ListTile(
            leading: AppIcon(icon, color: NChatTokens.accent),
            title: Text(title),
            onTap: () => Navigator.pop(context, kind),
          ),
      ],
    );
  }
}
