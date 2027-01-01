import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/services/artwork_palette_service.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicSheets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

String musicTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

String musicSourceLabel(AppLocalizations loc, MusicTrack track) =>
    switch (track.provider) {
      'device' => loc.musicDeviceAudio,
      'stream' => loc.musicDirectAudio,
      'youtube' => 'YouTube',
      _ => loc.plUnavailable,
    };

String musicArtistLabel(AppLocalizations loc, MusicTrack track) =>
    track.artist.isNotEmpty ? track.artist : musicSourceLabel(loc, track);

String musicByline(AppLocalizations loc, MusicTrack track) {
  final source = musicSourceLabel(loc, track);
  final artist = track.artist;
  if (artist.isEmpty || artist == source) return source;
  return track.playable ? '$artist · $source' : '$source · $artist';
}

/// Give recordings without embedded artwork the same visual identity on the
/// shelf, in the dock and behind the player, without requesting a remote cover.
MusicArtworkPalette musicCoverColors(AppColors colors, MusicTrack track) {
  final seed = track.id.hashCode;
  final primary = switch (seed % 3) {
    0 => colors.iris,
    1 => colors.sky,
    _ => colors.peach,
  };
  final secondary = seed.isEven || primary == colors.iris
      ? colors.accent
      : colors.iris;
  return MusicArtworkPalette(primary: primary, secondary: secondary);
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
    if (track.isYouTube && track.art.isNotEmpty) {
      return FluentPoster(
        url: track.art,
        width: size,
        height: size,
        radius: effectiveRadius,
      );
    }
    if (track.isNative) {
      final colors = context.appColors;
      final palette = musicCoverColors(colors, track);
      final sleeve = CustomPaint(
        painter: _RecordSleeve(
          Color.lerp(colors.layer, palette.primary, .78)!,
          Color.lerp(colors.layer, palette.secondary, .28)!,
          colors.text,
        ),
      );
      final image = track.art.isEmpty
          ? null
          : ArtworkPaletteService.coverProvider(track.art);
      final pixels = size * MediaQuery.devicePixelRatioOf(context);
      final decodeWidth = ((pixels / 32).ceil() * 32).clamp(32, 2048);
      return ClipRRect(
        borderRadius: BorderRadius.circular(effectiveRadius),
        child: SizedBox.square(
          dimension: size,
          child: image == null
              ? sleeve
              : Image(
                  image: ResizeImage(image, width: decodeWidth),
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => sleeve,
                  frameBuilder: (_, child, frame, _) =>
                      frame == null ? sleeve : child,
                ),
        ),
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

class _RecordSleeve extends CustomPainter {
  const _RecordSleeve(this.primary, this.secondary, this.ink);
  final Color primary;
  final Color secondary;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final brush = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primary, secondary],
      ).createShader(rect);
    canvas.drawRect(rect, brush);
    final center = rect.center;
    final radius = size.shortestSide * .36;
    brush
      ..shader = null
      ..color = ink.withValues(alpha: .16);
    canvas.drawCircle(center, radius, brush);
    brush
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * .012
      ..color = ink.withValues(alpha: .38);
    for (var i = 0; i < (radius < 30 ? 4 : 14); i++) {
      canvas.drawCircle(
        center,
        radius * (.95 - i * (radius < 30 ? .14 : .04)),
        brush,
      );
    }
    brush
      ..style = PaintingStyle.fill
      ..color = ink;
    canvas.drawCircle(center, radius * .32, brush);
    canvas.drawCircle(center, radius * .075, brush..color = secondary);
  }

  @override
  bool shouldRepaint(_RecordSleeve old) =>
      primary != old.primary || secondary != old.secondary || ink != old.ink;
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
  if (!track.isYouTube) return;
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
          ? (true, m.playing, m.loading, m.failed, track.seconds)
          : (false, false, false, false, track.seconds),
    );
    final loc = AppLocalizations.of(context);
    return AppPressable(
      transparentSurface: true,
      selectedColor: context.appColors.accentSoft,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: track.playable
          ? onTap
          : () => chooseMusicReplacement(
              context,
              context.read<MusicController>(),
              track,
            ),
      onLongPress: () => showTrackContextSheet(
        context,
        context.read<MusicController>(),
        track,
        playlistName: playlistName,
        playlistIndex: playlistIndex,
      ),
      selected: active,
      semanticsLabel: !track.playable
          ? '${loc.plUnavailable} · ${track.title} · ${loc.plReplace}'
          : '${active ? loc.musicNow : loc.musicPlay} · ${track.title}',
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
                        failed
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
                  !track.playable
                      ? musicByline(loc, track)
                      : seconds > 0
                      ? '${musicArtistLabel(loc, track)} · ${musicTime(seconds)}'
                      : musicArtistLabel(loc, track),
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
            if (!track.playable)
              AppIconButton(
                icon: Icons.find_replace_rounded,
                tooltip: loc.plReplace,
                onPressed: () => chooseMusicReplacement(
                  context,
                  context.read<MusicController>(),
                  track,
                ),
              )
            else if (MediaQuery.sizeOf(context).width >= 350)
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
