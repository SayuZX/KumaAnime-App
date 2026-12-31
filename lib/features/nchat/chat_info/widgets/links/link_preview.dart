import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/browse.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/links/link_metadata.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_actions.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart'
    show CallRooms;
import 'package:kumaanime/features/nchat/invitations/space_link.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart'
    show openNovaProfileLink;
import 'package:kumaanime/features/nchat/profile/shared_avatar.dart';
import 'package:kumaanime/features/nchat/quests/mission_routes.dart'
    show openMission;
import 'package:kumaanime/features/nchat/quests/mission_center.dart'
    show MissionCenter;
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show autoDownloadAllowed;
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanInvitePage.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openNChatLink(
  BuildContext context,
  Uri target,
  ChatMessage message,
) async {
  final l = AppLocalizations.of(context);
  final chat = ChatService.instance;
  final uid = chat.uid;
  if (uid == null || message.deleted || message.isHiddenFor(uid)) return;
  final share = nchatShareOf(message);
  try {
    if (share != null &&
        (share.source == 'novaContent' || share.source == 'novaParty') &&
        shareUri(share) == target) {
      await NChatRoutes.push<void>(
        context,
        share.source == 'novaParty'
            ? NovaContentPartyPage(refId: share.refId)
            : NovaContentDetailPage(id: share.refId),
      );
      return;
    }
    if (share != null &&
        share.kind.name == 'film' &&
        shareUri(share) == target) {
      final source = FilmSource.values
          .where((s) => s.name == share.source.toLowerCase())
          .firstOrNull;
      await NChatRoutes.push<void>(
        context,
        AndroidFilmDetailPage(
          filmId: share.refId,
          fallbackTitle: share.title,
          sourceHint: source,
        ),
      );
      return;
    }
    final uri = safeMediaUri(target.toString(), link: true);
    if (uri == null) {
      AppNotification.warning(l.ncLinkInvalid);
      return;
    }
    final section =
        uri.host == 'n.chat' &&
            uri.scheme == 'https' &&
            uri.pathSegments.length >= 2
        ? uri.pathSegments.first
        : null;
    if (CallRooms.isLink(uri)) {
      await CallRooms.openLink(context, uri);
    } else if (section == 'profile') {
      await openNovaProfileLink(context, uri);
    } else if (section == 'world') {
      await openMission(context, 'world', uid);
    } else if (section == 'quest' || section == 'quests') {
      await NChatRoutes.push<void>(context, const MissionCenter());
    } else if (section == 'event' || section == 'events') {
      if (uri.pathSegments.last == 'referral') {
        await openMission(context, 'referral', uid);
      } else {
        await NChatRoutes.push<void>(context, const MissionCenter());
      }
    } else if (uri.scheme == 'kumaanime' && uri.host == 'info') {
      await NChatRoutes.push<void>(
        context,
        Info(id: int.parse(uri.queryParameters['id']!)),
      );
    } else if (uri.scheme == 'kumaanime' && uri.host == 'clan') {
      final token = ClanInvite.parseToken(uri.queryParameters['invite'] ?? '');
      if (token == null) {
        AppNotification.warning(l.ncInviteInvalid);
        return;
      }
      await AndroidClanInvitePage.open(context, token);
    } else if (SpaceLink.parse(uri.toString()) != null) {
      final room = await chat.resolveInvite(uri.toString());
      if (!context.mounted || chat.uid != uid) return;
      if (room == null || room.kind == 'direct' || room.kind == 'support') {
        AppNotification.warning(l.ncInviteInvalid);
        return;
      }
      await openChatInvite(context, room);
    } else if (uri.scheme == 'kumaanime' ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      AppNotification.error(l.ncShareFailed);
    }
  } on Exception {
    if (context.mounted) AppNotification.error(l.ncShareFailed);
  }
}

class NChatLinkPreview extends StatelessWidget {
  const NChatLinkPreview({
    super.key,
    required this.message,
    required this.url,
    required this.roomId,
    this.sender = '',
    this.trailing,
    this.onTap,
    this.compact = false,
    this.onLongPress,
  });

  final ChatMessage message;
  final String url, roomId, sender;
  final Widget? trailing;
  final VoidCallback? onTap, onLongPress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final data = nchatShareOf(message);
    final linked = data != null && shareUri(data)?.toString() == url
        ? data
        : null;
    final uri = linked == null
        ? safeMediaUri(url, link: true)
        : shareUri(linked);
    if (uri == null ||
        message.deleted ||
        message.isHiddenFor(storageOwner ?? ''))
      return const SizedBox.shrink();
    final settings = NChatSettings.instance;
    final preview = settings.flag('linkPreview', room: roomId) &&
        NChatPerformance.active(context);
    final profile = linked?.kind == NChatShareKind.profile && uri.host == 'n.chat';
    final externalLink = linked == null && uri.host != 'n.chat' && uri.scheme == 'https';
    final fetch =
        preview && (profile || externalLink) &&
        autoDownloadAllowed(
          NChatUsage.instance.network,
          wifi: settings.flag('autoWifi', room: roomId),
          mobile: settings.flag('autoMobile', room: roomId),
          roaming: settings.flag('autoRoaming', room: roomId),
          saver: settings.flag('dataSaver'),
          lowBandwidth: settings.flag('lowBandwidth'),
          thumbnail: true,
        );
    Widget content(NChatLinkMetadata? meta) {
      final l = AppLocalizations.of(context);
      final colors = context.appColors;
      final (kind, icon) = _category(l, uri, linked);
      final picture = preview && !CallRooms.isLink(uri)
          ? safeMediaUri(linked?.poster ?? '') ?? meta?.image
          : null;
      final title = linked?.title ?? meta?.title ?? '';
      final summary = linked?.subtitle ?? meta?.description ?? '';
      final domain = uri.scheme == 'kumaanime' ? kind : uri.host;
      final description = summary.isNotEmpty
          ? summary
          : uri.scheme == 'kumaanime'
          ? ''
          : url;
      final favicon = meta?.icon;
      final fallback = Center(child: AppIcon(icon, color: colors.accent));
      final photoSize = compact
          ? AppSpacing.touchTarget
          : AppSpacing.touchTarget + AppSpacing.lg;
      Widget pictureWidget() {
        if (linked != null && profile) {
          if (!fetch) return fallback;
          return SharedProfileAvatar(
            uid: linked.refId,
            name: linked.title,
            size: photoSize,
            fallback: fallback,
          );
        }
        return picture == null ? fallback : _asset(picture, fallback);
      }
      final row = Row(
        children: [
          if (preview) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: ColoredBox(
                color: colors.accentSoft,
                child: SizedBox.square(
                  dimension: photoSize,
                  child: pictureWidget(),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (preview && favicon != null) ...[
                      SizedBox.square(
                        dimension: AppIconSize.sm,
                        child: _asset(
                          favicon,
                          const AppIcon(AppIcons.globe, size: AppIconSize.sm),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                    Expanded(
                      child: Text(
                        [
                          if (kind != domain && kind.isNotEmpty) kind,
                          domain,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.caption.copyWith(
                          color: colors.accent,
                        ),
                      ),
                    ),
                  ],
                ),
                if (title.isNotEmpty)
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: colors.typography.bodyStrong,
                  ),
                if (description.isNotEmpty)
                  Text(
                    description,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: colors.typography.body,
                  ),
                if (!compact && sender.isNotEmpty)
                  Text(
                    mediaStamp(context, message, sender),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: colors.typography.caption,
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      );
      final tile = InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap ?? () => openNChatLink(context, uri, message),
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: row,
        ),
      );
      return compact
          ? tile
          : NovaMediaCard(padding: EdgeInsets.zero, child: tile);
    }

    if (!fetch || !externalLink) return content(null);
    return FutureBuilder<NChatLinkMetadata>(
      key: ValueKey((roomId, url)),
      future: LinkMetadataCache.load(roomId, uri),
      builder: (_, snapshot) => content(snapshot.data),
    );
  }

  Widget _asset(Uri url, Widget fallback) => _LinkAsset(
    key: ValueKey((roomId, url)),
    room: roomId,
    url: url,
    fallback: fallback,
  );

  (String, Object) _category(
    AppLocalizations l,
    Uri uri,
    NChatShareData? share,
  ) {
    if (CallRooms.isLink(uri)) return (l.grLink, AppIcons.call);
    if (share?.source == 'novaParty') return (l.cbParty, AppIcons.userGroup);
    if (share?.source == 'novaContent')
      return (l.cbDiscover, AppIcons.bookmark01);
    final host = uri.host;
    final part = uri.pathSegments.firstOrNull;
    final key = share != null && !share.isArticle
        ? share.kind.name
        : (uri.scheme == 'kumaanime'
              ? host
              : host == 'n.chat'
              ? part
              : host == 'open.spotify.com' ||
                    host == 'music.apple.com' ||
                    host == 'music.youtube.com'
              ? (uri.pathSegments.contains('playlist') ? 'playlist' : 'song')
              : host == 'anilist.co' || host == 'myanimelist.net'
              ? part
              : null);
    return switch (key) {
      'anime' || 'info' => (l.ncShareTabAnime, AppIcons.tv01),
      'episode' => (l.ncmEpisode, AppIcons.playCircle02),
      'film' || 'movie' || 'series' => (
        share?.series == true || key == 'series'
            ? l.ncShareSeries
            : l.ncShareMovie,
        AppIcons.film01,
      ),
      'profile' => (l.ncmProfile, AppIcons.userCircle),
      'song' || 'music' || 'track' => (l.ncmMusic, AppIcons.headphones),
      'playlist' => (l.ncmPlaylist, AppIcons.listView),
      'group' ||
      'join' ||
      'chat' ||
      'private' => (l.ncmGroupInvite, AppIcons.userGroup),
      'clan' => (l.ncmClanInvite, AppIcons.shieldUser),
      'quest' || 'quests' => (l.ncQuests, AppIcons.award01),
      'event' || 'events' => (l.ncmEvent, AppIcons.calendar03),
      'world' => (l.ncmWorld, AppIcons.gameController03),
      'community' => (l.ncmCommunityInvite, AppIcons.userMultiple),
      _ =>
        host == 'n.chat'
            ? (l.ncmCommunityInvite, AppIcons.userMultiple)
            : ('', AppIcons.link01),
    };
  }
}

class _LinkAsset extends StatefulWidget {
  const _LinkAsset({
    super.key,
    required this.room,
    required this.url,
    required this.fallback,
  });
  final String room;
  final Uri url;
  final Widget fallback;

  @override
  State<_LinkAsset> createState() => _LinkAssetState();
}

class _LinkAssetState extends State<_LinkAsset> {
  late final NChatDownload _task;
  @override
  void initState() {
    super.initState();
    _task = NChatDownloads.instance.task(
      widget.room,
      ChatMessage(
        id: 'link-preview',
        senderId: '',
        type: MessageType.image,
        mediaUrl: widget.url.toString(),
        extras: {'thumbnailUrl': widget.url.toString()},
      ),
      thumbnail: true,
    );
    _task.start(automatic: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _task,
    builder: (_, _) {
      final file = _task.file;
      return file == null
          ? widget.fallback
          : Image.file(
              file,
              fit: BoxFit.cover,
              cacheWidth: 192,
              errorBuilder: (_, _, _) => widget.fallback,
            );
    },
  );
}
