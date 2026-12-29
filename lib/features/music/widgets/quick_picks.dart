part of '../../../ui/pages/music/musicPage.dart';

class _QuickPicks extends StatelessWidget {
  const _QuickPicks({required this.tracks, required this.start});
  final List<MusicTrack> tracks;
  final int start;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    final colors = context.appColors;
    final count = math.min(12, tracks.length) - start;
    final scaler = MediaQuery.textScalerOf(context);
    final lineHeight = math.max(
      tracks.first.isYouTube ? 82.0 : 72.0,
      16.0 + scaler.scale(16) * 1.4 + scaler.scale(13) * 1.4,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final pages = (count + 3) ~/ 4;
        final columns = (constraints.maxWidth ~/ 340).clamp(1, pages);
        final peek = pages > columns && constraints.maxWidth > 316 ? 36 : 0;
        final width = (constraints.maxWidth - peek) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      loc.musicQuickPicks,
                      style: colors.typography.title.copyWith(
                        fontSize: 23,
                        letterSpacing: -.6,
                      ),
                    ),
                  ),
                  Text(
                    tracks.first.isAudius ? 'Audius' : 'YouTube',
                    style: colors.typography.caption,
                  ),
                ],
              ),
            ),
            SizedBox(
              height: lineHeight * math.min(4, count),
              child: _PickPager(
                fraction: width / constraints.maxWidth,
                pages: pages,
                itemBuilder: (context, page) => Column(
                  children: [
                    for (
                      var i = page * 4;
                      i < math.min(count, page * 4 + 4);
                      i++
                    )
                      SizedBox(
                        height: lineHeight,
                        child: _QuickPickRow(
                          track: tracks[start + i],
                          onPlay: () => music.start(tracks, start + i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}

class _PickPager extends StatefulWidget {
  const _PickPager({
    required this.fraction,
    required this.pages,
    required this.itemBuilder,
  });
  final double fraction;
  final int pages;
  final IndexedWidgetBuilder itemBuilder;
  @override
  State<_PickPager> createState() => _PickPagerState();
}

class _PickPagerState extends State<_PickPager> {
  late PageController _controller = PageController(
    viewportFraction: widget.fraction,
  );

  @override
  void didUpdateWidget(_PickPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fraction != widget.fraction) {
      final page = _controller.hasClients ? _controller.page?.round() ?? 0 : 0;
      _controller.dispose();
      _controller = PageController(
        initialPage: page.clamp(0, widget.pages - 1),
        viewportFraction: widget.fraction,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    key: ValueKey(widget.fraction),
    controller: _controller,
    padEnds: false,
    itemCount: widget.pages,
    itemBuilder: widget.itemBuilder,
    allowImplicitScrolling: true,
  );
}

class _QuickPickRow extends StatelessWidget {
  const _QuickPickRow({required this.track, required this.onPlay});
  final MusicTrack track;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final active = context.select(
      (MusicController m) =>
          m.current?.id == track.id && m.current?.provider == track.provider,
    );
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPlay,
            onLongPress: () => showTrackContextSheet(
              context,
              context.read<MusicController>(),
              track,
            ),
            child: Row(
              children: [
                if (track.isYouTube)
                  FluentPoster(
                    url: track.art,
                    width: 120,
                    height: 70,
                    radius: 10,
                  )
                else
                  TrackCover(track, size: 56, radius: AppRadius.sm),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.bodyStrong.copyWith(
                          fontSize: 16,
                          height: 1.3,
                          color: active ? colors.accent : colors.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        track.isAudius && track.seconds > 0
                            ? '${track.artist} · ${musicTime(track.seconds)}'
                            : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: colors.typography.caption.copyWith(
                          fontSize: 13,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        TrackMenu(track),
      ],
    );
  }
}
