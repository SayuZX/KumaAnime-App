import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/profile/shared_avatar.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class NChatRichPreviewCard extends StatelessWidget {
  const NChatRichPreviewCard({
    super.key,
    required this.share,
    required this.room,
    this.onTap,
  });
  final NChatShareData share;
  final String room;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final settings = NChatSettings.instance;
    final (icon, label) = switch (share.kind) {
      _ when share.source == 'novaParty' => (AppIcons.userGroup, loc.cbParty),
      _ when share.source == 'novaContent' => (
        AppIcons.bookmark01,
        loc.cbDiscover,
      ),
      NChatShareKind.anime => (AppIcons.playCircle, loc.ncShareTabAnime),
      NChatShareKind.film => (AppIcons.film01, loc.ncShareTabFilm),
      NChatShareKind.article => (AppIcons.news01, loc.ncShareTabArticle),
      NChatShareKind.episode => (AppIcons.playCircle, loc.roomEpisode),
      NChatShareKind.profile => (AppIcons.userCircle, loc.ncProfile),
      NChatShareKind.song => (AppIcons.audioWave01, loc.roomSong),
      NChatShareKind.playlist => (AppIcons.listView, loc.roomPlaylist),
      NChatShareKind.community => (AppIcons.userGroup, loc.ncCommunityInfo),
    };
    final poster = safeMediaUri(share.poster);
    final profile = share.kind == NChatShareKind.profile &&
        shareUri(share)?.host == 'n.chat';
    final canFetch =
        (poster != null || profile) &&
        autoDownloadAllowed(
          NChatUsage.instance.network,
          wifi: settings.flag('autoWifi', room: room),
          mobile: settings.flag('autoMobile', room: room),
          roaming: settings.flag('autoRoaming', room: room),
          saver: settings.flag('dataSaver'),
          lowBandwidth: settings.flag('lowBandwidth'),
          thumbnail: true,
        );
    Widget artwork() {
      final fallback = Center(child: AppIcon(icon, color: colors.accent));
      if (!canFetch) return fallback;
      if (profile) {
        return Center(
          child: SharedProfileAvatar(
            uid: share.refId,
            name: share.title,
            size: AppSpacing.touchTarget,
            fallback: fallback,
          ),
        );
      }
      return CachedNetworkImage(
        imageUrl: poster.toString(),
        memCacheWidth: 180,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => fallback,
      );
    }
    return NovaChatCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: SizedBox(
              width: AppSpacing.touchTarget,
              height: AppSpacing.touchTarget * 1.35,
              child: ColoredBox(
                color: colors.layerAlt,
                child: artwork(),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: colors.typography.caption.copyWith(
                    color: colors.accent,
                  ),
                ),
                Text(
                  share.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: colors.typography.bodyStrong,
                ),
                if (share.subtitle.isNotEmpty)
                  Text(
                    share.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: colors.typography.caption,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
