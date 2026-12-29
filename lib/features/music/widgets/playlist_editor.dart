part of '../../../ui/pages/music/musicDetailPages.dart';

class _PlaylistEditor extends StatelessWidget {
  const _PlaylistEditor({required this.name, required this.tracks});
  final String name;
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    void move(int from, int to) => music.reorderPlaylist(name, from, to);
    return SliverReorderableList(
      itemCount: tracks.length,
      onReorderItem: move,
      onReorderStart: (_) => music.preferences.feedback(),
      proxyDecorator: (child, _, _) =>
          Material(color: colors.layer, child: child),
      itemBuilder: (context, index) {
        final track = tracks[index];
        return Row(
          key: ValueKey((track, index)),
          children: [
            AppIconButton(
              icon: Icons.remove_circle_outline_rounded,
              tooltip: loc.musicUnsave,
              color: colors.danger,
              onPressed: () => music.removePlaylistTrack(name, index),
            ),
            Expanded(child: _SongLabel(track)),
            if (tracks.length > 1)
              ReorderableDragStartListener(
                index: index,
                child: PopupMenuButton<int>(
                  tooltip: loc.musicMoveSong,
                  icon: const Icon(Icons.drag_handle_rounded),
                  onSelected: (to) => move(index, to),
                  itemBuilder: (_) => [
                    if (index > 0)
                      PopupMenuItem(
                        value: index - 1,
                        child: Text(loc.musicMoveUp),
                      ),
                    if (index + 1 < tracks.length)
                      PopupMenuItem(
                        value: index + 1,
                        child: Text(loc.musicMoveDown),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

Future<void> _addSongs(
  BuildContext context,
  MusicController music,
  String name,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) =>
        ChangeNotifierProvider.value(value: music, child: _SongPicker(name)),
  ),
);

class _SongPicker extends StatefulWidget {
  const _SongPicker(this.name);
  final String name;

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  late final _music = context.read<MusicController>();
  late final _library = _libraryTracks();
  MusicSourceType _source = MusicSourceType.youtube;
  String _query = '';
  Future<List<MusicTrack>>? _request;

  List<MusicTrack> _libraryTracks() {
    final seen = <(String, String)>{};
    return [
      for (final song
          in _music.favorites
              .followedBy(_music.history)
              .followedBy(_music.queue)
              .followedBy(
                _music.playlists.entries
                    .where((entry) => entry.key != widget.name)
                    .expand((entry) => entry.value),
              ))
        if (seen.add((song.provider, song.id))) song,
    ];
  }

  List<MusicTrack> _matches(String text) {
    final terms = text.toLowerCase().split(RegExp(r'\s+'));
    return _library
        .where((track) {
          final name = '${track.title} ${track.artist}'.toLowerCase();
          return terms.every(name.contains);
        })
        .toList(growable: false);
  }

  void _search(String text, {MusicSourceType? source, bool retry = false}) {
    final query = text.trim();
    if (!retry && query == _query && (source == null || source == _source))
      return;
    setState(() {
      _query = query;
      if (source != null) _source = source;
      _request = query.isEmpty
          ? null
          : _music.repository.loadShelfTracks(
              query,
              source: _source,
              refresh: retry,
            );
      _request?.ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    context.select((MusicController m) => m.playlistsRevision);
    final selected = {
      for (final track in _music.playlists[widget.name]!)
        (track.provider, track.id),
    };
    return Scaffold(
      appBar: FluentAppBar(
        title: widget.name,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(loc.sheetDone),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AppSearchField(
                        margin: const EdgeInsetsDirectional.only(
                          start: AppSpacing.md,
                        ),
                        hint: loc.musicSearch,
                        onChanged: _search,
                        onSubmitted: _search,
                      ),
                    ),
                    MusicSourcePicker(
                      source: _source,
                      onChanged: (source) => _search(_query, source: source),
                    ),
                  ],
                ),
                Expanded(
                  child: FutureBuilder<List<MusicTrack>>(
                    future: _request,
                    builder: (context, snapshot) {
                      if (_request != null &&
                          snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: AppLoading());
                      }
                      final failed = _request != null && snapshot.hasError;
                      final local =
                          _request != null && (snapshot.data?.isEmpty ?? true);
                      final songs = _request == null
                          ? _library
                          : local
                          ? _matches(_query)
                          : snapshot.requireData;
                      if (songs.isEmpty) {
                        return Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(AppSpacing.lg),
                            child: NovaFeedback(
                              icon: NovaIcons.music,
                              error: failed,
                              message: _request == null
                                  ? (loc.musicFindForPlaylist)
                                  : failed
                                  ? musicErrorMessage(loc, snapshot.error)
                                  : loc.musicEmpty,
                              actionLabel: failed ? loc.retry : null,
                              onAction: failed
                                  ? () => _search(_query, retry: true)
                                  : null,
                            ),
                          ),
                        );
                      }
                      return ListView.builder(
                        key: ValueKey((_query, _source)),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        itemCount: songs.length + (local ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (local && index == 0) {
                            return NovaFeedback(
                              title: loc.musicLocalLibrary,
                              icon: NovaIcons.library,
                              compact: true,
                              error: failed,
                              message: failed
                                  ? musicErrorMessage(loc, snapshot.error)
                                  : '',
                              actionIcon: failed ? AppIcons.refresh : null,
                              actionLabel: failed ? loc.retry : null,
                              onAction: failed
                                  ? () => _search(_query, retry: true)
                                  : null,
                            );
                          }
                          final track = songs[index - (local ? 1 : 0)];
                          final saved = selected.contains((
                            track.provider,
                            track.id,
                          ));
                          return Row(
                            children: [
                              Expanded(child: _SongLabel(track)),
                              AppIconButton(
                                icon: saved
                                    ? Icons.check_circle_rounded
                                    : Icons.add_circle_outline_rounded,
                                tooltip: saved ? loc.musicUnsave : loc.musicAdd,
                                isSelected: saved,
                                color: saved ? context.appColors.accent : null,
                                onPressed: () {
                                  _music.preferences.feedback();
                                  _music.editPlaylist(
                                    widget.name,
                                    track,
                                    remove: saved,
                                  );
                                },
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SongLabel extends StatelessWidget {
  const _SongLabel(this.track);
  final MusicTrack track;

  @override
  Widget build(BuildContext context) {
    final type = context.appColors.typography;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          TrackCover(track, size: 44, radius: AppRadius.sm),
          const SizedBox(width: AppSpacing.itemLoose),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong,
                ),
                Text(
                  '${track.artist} · ${track.isYouTube ? 'YouTube' : 'Audius'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
