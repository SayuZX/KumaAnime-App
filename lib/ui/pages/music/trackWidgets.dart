import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicSheets.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

String musicTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

class MusicSourcePicker extends StatelessWidget {
  const MusicSourcePicker({
    super.key,
    required this.source,
    required this.onChanged,
  });
  final MusicSourceType source;
  final ValueChanged<MusicSourceType> onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return PopupMenuButton<MusicSourceType>(
      tooltip: loc.musicSourcePicker,
      initialValue: source,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSpacing.touchTarget),
        visualDensity: VisualDensity.standard,
      ),
      icon: AppIcon(
        source == MusicSourceType.audius
            ? Icons.graphic_eq_rounded
            : Icons.smart_display_outlined,
        size: AppIconSize.md,
        color: context.appColors.text,
      ),
      onSelected: onChanged,
      itemBuilder: (_) => [
        PopupMenuItem(
          value: MusicSourceType.youtube,
          child: Text(loc.musicYoutubeVideo),
        ),
        PopupMenuItem(
          value: MusicSourceType.audius,
          child: const Text('Audius audio'),
        ),
      ],
    );
  }
}

class TrackCover extends StatelessWidget {
  const TrackCover(this.track, {super.key, required this.size, this.radius});
  final MusicTrack track;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final effectiveRadius =
        radius ??
        (size > 160
            ? AppRadius.xl
            : size > 64
            ? AppRadius.lg
            : AppRadius.md);
    if (track.art.isNotEmpty) {
      return FluentPoster(
        url: track.art,
        width: size,
        height: size,
        radius: effectiveRadius,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.appColors.layerAlt,
        borderRadius: BorderRadius.circular(effectiveRadius),
      ),
      child: Center(
        child: NovaIcon(
          track.isYouTube ? NovaIcons.playCircle : NovaIcons.music,
          semanticLabel: track.isYouTube ? 'YouTube' : null,
          size: (size * .46).clamp(12.0, AppIconSize.illustration),
          color: context.appColors.textSub,
        ),
      ),
    );
  }
}

class TrackFavorite extends StatelessWidget {
  const TrackFavorite(this.track, {super.key, this.color});
  final MusicTrack track;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final liked = context.select<MusicController, bool>((m) => m.liked(track));
    return IconButton(
      tooltip: liked ? loc.musicUnfavorite : loc.musicFavorite,
      isSelected: liked,
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      icon: AppSwap(
        child: AppIcon(
          NovaIcons.favorite,
          active: liked,
          key: ValueKey(liked),
          color: liked
              ? context.appColors.accent
              : (color ?? context.appColors.textSub),
          size: AppIconSize.nav,
        ),
      ),
      onPressed: () => context.read<MusicController>().favorite(track),
    );
  }
}

Future<void> openTrackSource(BuildContext context, MusicTrack track) async {
  try {
    if (await launchUrl(track.source, mode: LaunchMode.externalApplication)) {
      return;
    }
  } on Exception {
    // No browser registered on this device.
  }
  if (context.mounted) {
    AppNotification.error(AppLocalizations.of(context).musicLinkError);
  }
}

class TrackMenu extends StatelessWidget {
  const TrackMenu(this.track, {super.key, this.playlist, this.playlistIndex});
  final MusicTrack track;
  final String? playlist;
  final int? playlistIndex;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    return IconButton(
      tooltip: AppLocalizations.of(context).musicTrackMenu,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSpacing.touchTarget),
      ),
      icon: AppIcon(
        AppIcons.moreVertical,
        size: AppIconSize.md,
        color: context.appColors.textSub,
      ),
      onPressed: () => showTrackContextSheet(
        context,
        music,
        track,
        playlistName: playlist,
        playlistIndex: playlistIndex,
      ),
    );
  }
}

class MusicTrackRow extends StatelessWidget {
  const MusicTrackRow(
    this.track, {
    super.key,
    required this.onTap,
    this.playlistName,
    this.playlistIndex,
    this.indexLabel,
    this.trailing,
  });

  final MusicTrack track;
  final VoidCallback onTap;
  final String? playlistName;
  final int? playlistIndex;
  final String? indexLabel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final (active, playing, loading, failed, seconds) = context.select(
      (MusicController m) =>
          m.current?.id == track.id && m.current?.provider == track.provider
          ? (
              true,
              m.playing,
              m.loading,
              m.failed,
              track.isYouTube ? track.seconds : m.duration ~/ 1000,
            )
          : (false, false, false, false, track.seconds),
    );
    final loc = AppLocalizations.of(context);
    return AppPressable(
      transparentSurface: true,
      selectedColor: context.appColors.accentSoft,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: onTap,
      onLongPress: track.isYouTube
          ? null
          : () => showTrackContextSheet(
              context,
              context.read<MusicController>(),
              track,
              playlistName: playlistName,
              playlistIndex: playlistIndex,
            ),
      selected: active,
      semanticsLabel:
          '${active ? loc.musicNow : loc.musicPlay} · ${track.title}',
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.itemTight),
      child: Row(
        children: [
          if (indexLabel != null)
            SizedBox(
              width: 26,
              child: Text(
                indexLabel!,
                textAlign: TextAlign.center,
                style: context.appColors.typography.caption.copyWith(
                  color: active
                      ? context.appColors.accent
                      : context.appColors.textSub,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Stack(
            children: [
              TrackCover(track, size: 48, radius: 8),
              if (active && trailing == null)
                PositionedDirectional(
                  bottom: 0,
                  end: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: context.appColors.accent,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: AppIcon(
                        track.isYouTube
                            ? AppIcons.audioWave01
                            : failed
                            ? Icons.refresh_rounded
                            : loading
                            ? Icons.hourglass_top_rounded
                            : playing
                            ? AppIcons.audioWave01
                            : AppIcons.pause,
                        color: context.appColors.onAccent,
                        size: AppIconSize.sm,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  style: context.appColors.typography.bodyStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  seconds > 0
                      ? '${track.artist} · ${musicTime(seconds)}'
                      : track.artist,
                  style: context.appColors.typography.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (trailing != null)
            trailing!
          else ...[
            if (track.isYouTube || MediaQuery.sizeOf(context).width >= 350)
              TrackFavorite(track),
            TrackMenu(
              track,
              playlist: playlistName,
              playlistIndex: playlistIndex,
            ),
          ],
        ],
      ),
    );
  }
}
