part of 'mini_player_bar.dart';

class _MiniControls extends StatelessWidget {
  const _MiniControls({
    required this.track,
    required this.compact,
    required this.restHeight,
    required this.multiple,
    required this.doubleTapFavorite,
    required this.expand,
  });

  final MusicTrack track;
  final bool compact;
  final ValueGetter<double> restHeight;
  final bool multiple;
  final bool doubleTapFavorite;
  final VoidCallback expand;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final (failed, external, playing, loading) = context.select(
      (MusicController m) => (m.failed, m.videoExternal, m.playing, m.loading),
    );
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final subtitle = external
        ? loc.musicWatchYouTube
        : failed
        ? loc.musicUnavailable
        : track.artist;
    final reduced = AppAnimations.disabled(context);
    final minHeight = compact ? 52.0 : 64.0;
    final baseSize = compact ? 40.0 : 48.0;
    // Keep the decode width stable as the surrounding Hero grows.
    final image = TrackCover(
      track,
      size: baseSize,
      radius: compact ? AppRadius.pill : AppRadius.sm,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final showArt = width >= 226;
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
        final showNext =
            !compact &&
            multiple &&
            width >=
                (largeText
                    ? 356
                    : track.isAudius
                    ? 290
                    : 308);
        final showPrevious =
            track.isAudius && showNext && width >= (largeText ? 440 : 390);
        final showStop = width >= 168;
        final controls =
            1 +
            (showNext ? 1 : 0) +
            (showStop ? 1 : 0) +
            (showPrevious ? 1 : 0);
        final maxSize = width - controls * AppSpacing.touchTarget - 92;
        final lift = constraints.minHeight - restHeight();
        final artSize =
            baseSize + lift.clamp(0.0, math.max(0.0, maxSize - baseSize));
        final cover = SizedBox.square(dimension: artSize, child: image);
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  label: '${loc.musicNow} · ${track.title} · $subtitle',
                  button: true,
                  excludeSemantics: true,
                  onTap: expand,
                  child: InkWell(
                    onTap: expand,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minHeight),
                      child: Padding(
                        padding: EdgeInsetsDirectional.fromSTEB(
                          compact ? 4 : 8,
                          compact ? 2 : 4,
                          4,
                          compact ? 2 : 4,
                        ),
                        child: Row(
                          children: [
                            if (showArt) ...[
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onDoubleTap: doubleTapFavorite
                                    ? () {
                                        music.preferences.feedback();
                                        music.favorite(track);
                                      }
                                    : null,
                                child: SizedBox.square(
                                  dimension: math.max(
                                    artSize,
                                    AppSpacing.touchTarget,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    clipBehavior: Clip.none,
                                    children: [
                                      if (reduced)
                                        cover
                                      else
                                        Hero(
                                          tag: 'music-cover-${track.id}',
                                          transitionOnUserGestures: true,
                                          curve: Curves.linear,
                                          flightShuttleBuilder: _coverFlight,
                                          createRectTween: (begin, end) =>
                                              RectTween(begin: begin, end: end),
                                          child: cover,
                                        ),
                                      if (doubleTapFavorite)
                                        PositionedDirectional(
                                          end: 0,
                                          bottom: 0,
                                          child: _FavoriteBadge(track),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: compact
                                    ? AppSpacing.xs
                                    : AppSpacing.itemLoose,
                              ),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: colors.typography.bodyStrong,
                                  ),
                                  Row(
                                    children: [
                                      if (track.explicit &&
                                          !external &&
                                          !failed &&
                                          width >= 168) ...[
                                        AppIcon(
                                          Icons.explicit_rounded,
                                          size: AppIconSize.xs,
                                          color: colors.textSub,
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                      ],
                                      Expanded(
                                        child: Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: colors.typography.caption
                                              .copyWith(
                                                color: failed && !external
                                                    ? colors.danger
                                                    : colors.textSub,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (showPrevious)
                AppIconButton(
                  icon: Icons.skip_previous_rounded,
                  tooltip: loc.musicPrevious,
                  onPressed: () {
                    music.preferences.feedback();
                    unawaited(music.previous());
                  },
                ),
              Stack(
                alignment: Alignment.center,
                children: [
                  if (!failed && !external)
                    Container(
                      width: compact ? 36 : 40,
                      height: compact ? 36 : 40,
                      decoration: BoxDecoration(
                        color: colors.text.withValues(alpha: .06),
                        shape: BoxShape.circle,
                      ),
                      child: _MiniProgress(
                        key: ValueKey(track),
                        loading: loading,
                      ),
                    ),
                  IconButton(
                    tooltip: external
                        ? loc.musicWatchYouTube
                        : failed
                        ? loc.retry
                        : playing || loading
                        ? loc.dlPause
                        : loc.musicPlay,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(AppSpacing.touchTarget),
                      visualDensity: VisualDensity.standard,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () {
                      music.preferences.feedback();
                      if (external) {
                        unawaited(openTrackSource(context, track));
                      } else {
                        unawaited(music.toggle());
                      }
                    },
                    icon: external || failed
                        ? AppIcon(
                            external
                                ? Icons.open_in_new_rounded
                                : Icons.refresh_rounded,
                            color: colors.text,
                          )
                        : track.isAudius && loading && reduced
                        ? AppIcon(
                            Icons.hourglass_top_rounded,
                            color: colors.text,
                          )
                        : MusicPlayGlyph(pausing: playing || loading, size: 24),
                  ),
                ],
              ),
              if (showNext)
                AppIconButton(
                  icon: AppIcons.next,
                  tooltip: loc.musicNext,
                  onPressed: () {
                    music.preferences.feedback();
                    unawaited(music.next());
                  },
                ),
              if (showStop)
                AppIconButton(
                  icon: AppIcons.cancel01,
                  iconSize: AppIconSize.sm,
                  tooltip: loc.musicStop,
                  color: colors.textSub,
                  onPressed: () {
                    music.preferences.feedback();
                    unawaited(music.stop());
                  },
                ),
              const SizedBox(width: AppSpacing.xs),
            ],
          ),
        );
      },
    );
  }
}

// Flutter normally flies the destination child. On collapse that would
// stretch the dock's thumbnail across the entire full-size artwork.
Widget _coverFlight(
  BuildContext context,
  Animation<double> progress,
  HeroFlightDirection direction,
  BuildContext from,
  BuildContext to,
) {
  final opening = direction == HeroFlightDirection.push;
  final full = ((opening ? to : from).widget as Hero).child;
  final mini = ((opening ? from : to).widget as Hero).child;
  final handoff = progress.drive(
    CurveTween(curve: const Interval(0, .36, curve: Curves.easeInOut)),
  );
  return Stack(
    fit: StackFit.expand,
    children: [
      FadeTransition(
        opacity: ReverseAnimation(handoff),
        child: FittedBox(child: mini),
      ),
      FadeTransition(
        opacity: handoff,
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: full,
        ),
      ),
    ],
  );
}

class _FavoriteBadge extends StatelessWidget {
  const _FavoriteBadge(this.track);
  final MusicTrack track;

  @override
  Widget build(BuildContext context) {
    final liked = context.select((MusicController m) => m.liked(track));
    if (!liked) return const SizedBox.shrink();
    final colors = context.appColors;
    return CircleAvatar(
      radius: 9,
      backgroundColor: colors.layer,
      child: NovaIcon(
        NovaIcons.favorite,
        variant: NovaIconVariant.filled,
        color: colors.accent,
        size: 12,
      ),
    );
  }
}

class _MiniProgress extends StatelessWidget {
  const _MiniProgress({super.key, required this.loading});
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final (duration, playing, speed) = context.select(
      (MusicController m) => (m.duration, m.playing, m.speed),
    );
    final reduced = AppAnimations.disabled(context);
    final colors = context.appColors;
    Widget ring(double? value) => CircularProgressIndicator(
      value: value,
      strokeWidth: 2,
      strokeCap: StrokeCap.round,
      padding: EdgeInsets.zero,
      color: colors.accent,
      backgroundColor: colors.text.withValues(alpha: .16),
    );
    return RepaintBoundary(
      child: loading && !reduced
          ? ring(null)
          : ValueListenableBuilder<int>(
              valueListenable: context.read<MusicController>().position,
              builder: (context, position, _) {
                if (duration <= 0) return ring(0);
                if (reduced || !playing) {
                  return ring((position / duration).clamp(0.0, 1.0));
                }
                return _PlayingRing(
                  position: position,
                  duration: duration,
                  speed: speed,
                  ring: ring,
                );
              },
            ),
    );
  }
}

/// Interpolate between confirmed positions, never ahead of the provider.
/// Desktop and Android report at different cadences (roughly 500/1000 ms).
class _PlayingRing extends StatefulWidget {
  const _PlayingRing({
    required this.position,
    required this.duration,
    required this.speed,
    required this.ring,
  });

  final int position;
  final int duration;
  final double speed;
  final Widget Function(double) ring;

  @override
  State<_PlayingRing> createState() => _PlayingRingState();
}

class _PlayingRingState extends State<_PlayingRing>
    with SingleTickerProviderStateMixin {
  double get _ratio => (widget.position / widget.duration).clamp(0.0, 1.0);
  late final _progress = AnimationController(vsync: this, value: _ratio);

  @override
  void didUpdateWidget(_PlayingRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position == widget.position &&
        oldWidget.duration == widget.duration) {
      return;
    }
    final elapsed = (widget.position - oldWidget.position) / widget.speed;
    if (oldWidget.duration != widget.duration ||
        elapsed <= 0 ||
        elapsed > 1500) {
      _progress.value = _ratio;
    } else {
      _progress.animateTo(
        _ratio,
        duration: Duration(milliseconds: elapsed.round()),
      );
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    builder: (_, _) => widget.ring(_progress.value),
  );
}
