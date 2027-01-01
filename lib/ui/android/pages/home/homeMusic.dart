part of 'androidHomePage.dart';

bool _isTrack(MusicTrack? current, MusicTrack track) =>
    current?.id == track.id && current?.provider == track.provider;

class _Listening extends StatelessWidget {
  const _Listening({
    required this.width,
    required this.gutter,
    required this.onMusic,
  });
  final double width;
  final double gutter;
  final VoidCallback onMusic;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final tracks = context.select((MusicController music) {
      final current = music.current;
      return [
        ...music.history
            .where((t) => t.playable && !_isTrack(current, t))
            .take(10),
      ];
    });
    if (tracks.isEmpty) return const SizedBox.shrink();
    final available = width - 2 * gutter;
    final scaler = MediaQuery.textScalerOf(context);
    final height = 26 + scaler.scale(14) * 1.4 + scaler.scale(13) * 1.3;
    return AppRail(
      title: loc.homeContinueListening,
      gutter: gutter,
      actionLabel: loc.homeViewAll,
      onAction: onMusic,
      height: height < 64 ? 64 : height,
      itemCount: tracks.length,
      itemBuilder: (context, index) => SizedBox(
        width: (available - (tracks.length > 1 ? 32 : 0)).clamp(220.0, 292.0),
        child: _TrackCard(tracks: tracks, index: index),
      ),
    );
  }
}

class _TrackCard extends StatelessWidget {
  const _TrackCard({required this.tracks, required this.index});
  final List<MusicTrack> tracks;
  final int index;

  @override
  Widget build(BuildContext context) {
    final track = tracks[index];
    final (active, playing, loading) = context.select(
      (MusicController music) => _isTrack(music.current, track)
          ? (true, music.playing, music.loading)
          : (false, false, false),
    );
    final music = context.read<MusicController>();
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    return AppAnimatedCard(
      border: false,
      onTap: active ? music.toggle : () => music.start(tracks, index),
      semanticsLabel: playing ? loc.dlPause : loc.musicPlay,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          TrackCover(track, size: 48, radius: AppRadius.sm),
          const SizedBox(width: AppSpacing.itemLoose),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong.copyWith(
                    color: active ? palette.accent : palette.text,
                    fontSize: 14,
                    height: 1.3,
                  ),
                ),
                Text(
                  musicArtistLabel(loc, track),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AppSwap(
            child: loading
                ? const AppLoading(size: 20)
                : AppIcon(
                    playing ? AppIcons.pause : AppIcons.play,
                    key: ValueKey(playing),
                    color: palette.accent,
                    size: AppIconSize.md,
                  ),
          ),
        ],
      ),
    );
  }
}

class _HomeAudioLibrary extends StatelessWidget {
  const _HomeAudioLibrary({required this.gutter});
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final tracks = context.select((MusicController m) => m.audioLibrary);
    final music = context.read<MusicController>();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: tracks.isEmpty
          ? NovaFeedback(
              compact: true,
              icon: Icons.audio_file_outlined,
              message: AppLocalizations.of(context).musicAudioEmpty,
            )
          : Column(
              children: [
                for (final (index, track) in tracks.take(3).indexed)
                  MusicTrackRow(
                    track,
                    onTap: () => _isTrack(music.current, track)
                        ? music.toggle()
                        : music.start(tracks, index),
                  ),
              ],
            ),
    );
  }
}

class _MusicDiscovery extends StatefulWidget {
  const _MusicDiscovery({
    super.key,
    required this.width,
    required this.gutter,
    required this.onMusic,
  });
  final double width;
  final double gutter;
  final VoidCallback onMusic;
  @override
  State<_MusicDiscovery> createState() => _MusicDiscoveryState();
}

class _MusicDiscoveryState extends State<_MusicDiscovery>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  late Future<List<MusicTrack>> _tracks;

  @override
  void initState() {
    super.initState();
    _tracks = context.read<MusicController>().repository.loadShelfTracks('');
    _tracks.ignore();
  }

  Future<void> reload() async {
    final request = context.read<MusicController>().repository.loadShelfTracks(
      '',
      refresh: true,
    );
    setState(() => _tracks = request);
    try {
      await request;
    } on Exception {
      // FutureBuilder renders the catalog error and retry action.
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    context.select(
      (MusicController m) => (m.tasteRevision, m.playlistsRevision),
    );
    final gutter = widget.gutter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeading(
          title: loc.homeMusicDiscovery,
          gutter: gutter,
          actionLabel: loc.homeViewAll,
          onAction: widget.onMusic,
        ),
        FutureBuilder<List<MusicTrack>>(
          future: _tracks,
          builder: (context, snapshot) {
            final candidates = snapshot.data;
            if (candidates == null || candidates.isEmpty) {
              if (!music.repository.youtubeConfigured && snapshot.hasError) {
                return _HomeAudioLibrary(gutter: gutter);
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: KumaShimmer(
                    enabled: !AppAnimations.disabled(context),
                    child: const Column(
                      spacing: AppSpacing.sm,
                      children: [
                        ShimmerBox(height: 64),
                        ShimmerBox(height: 64),
                        ShimmerBox(height: 64),
                      ],
                    ),
                  ),
                );
              }
              return snapshot.hasError
                  ? AndroidStateView.error(
                      compact: true,
                      body: musicErrorMessage(loc, snapshot.error),
                      onAction: reload,
                    )
                  : AndroidStateView.empty(
                      compact: true,
                      body: loc.musicEmpty,
                      actionLabel: loc.retry,
                      onAction: reload,
                    );
            }
            return ListenableBuilder(
              listenable: music.taste,
              builder: (context, _) {
                final tracks = MusicAffinity(
                  taste: music.taste,
                  history: music.history,
                  favorites: music.favorites,
                  playCounts: music.playCounts,
                  playlists: music.playlists.values,
                ).recommend(candidates, curated: true);
                if (tracks.isEmpty)
                  return AndroidStateView.empty(
                    compact: true,
                    body: loc.musicEmpty,
                    actionLabel: loc.homeViewAll,
                    onAction: () async => widget.onMusic(),
                  );
                final columns = ((widget.width - 2 * gutter) / 324)
                    .floor()
                    .clamp(1, 3);
                final count = tracks.length.clamp(1, columns * 3);
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < count; i += columns)
                        Row(
                          spacing: AppSpacing.md,
                          children: [
                            for (var j = 0; j < columns; j++)
                              Expanded(
                                child: i + j >= count
                                    ? const SizedBox.shrink()
                                    : MusicTrackRow(
                                        tracks[i + j],
                                        trailing: TrackFavorite(tracks[i + j]),
                                        onTap: () =>
                                            _isTrack(
                                              music.current,
                                              tracks[i + j],
                                            )
                                            ? music.toggle()
                                            : music.start(tracks, i + j),
                                      ),
                              ),
                          ],
                        ),
                      Text(
                        loc.musicCredit,
                        style: context.appColors.typography.caption,
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}
