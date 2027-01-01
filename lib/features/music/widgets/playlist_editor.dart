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
            Expanded(
              child: track.playable
                  ? _SongLabel(track)
                  : InkWell(
                      onTap: () =>
                          chooseMusicReplacement(context, music, track),
                      child: _SongLabel(track),
                    ),
            ),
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
    builder: (_) => ChangeNotifierProvider.value(
      value: music,
      child: _SongPicker(name: name),
    ),
  ),
);

Future<void> chooseMusicReplacement(
  BuildContext context,
  MusicController music,
  MusicTrack old,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => ChangeNotifierProvider.value(
      value: music,
      child: _SongPicker(replace: old),
    ),
  ),
);

class _SongPicker extends StatefulWidget {
  const _SongPicker({this.name, this.replace})
    : assert((name == null) != (replace == null));
  final String? name;
  final MusicTrack? replace;

  @override
  State<_SongPicker> createState() => _SongPickerState();
}

class _SongPickerState extends State<_SongPicker> {
  late final _music = context.read<MusicController>();
  late final _library = _libraryTracks();
  final _input = TextEditingController();
  final _selected = <(String, String), MusicTrack>{};
  final _remote = <String, MusicTrack>{};
  String _query = '';
  String? _next;
  Completer<void>? _request;
  Object? _error;

  @override
  void initState() {
    super.initState();
    final old = widget.replace;
    if (old != null) {
      _input.text = '${old.title} ${old.artist}'.trim();
      _search(_input.text);
    }
  }

  @override
  void dispose() {
    _request?.complete();
    _input.dispose();
    super.dispose();
  }

  List<MusicTrack> _libraryTracks() {
    final seen = <(String, String)>{};
    return [
      for (final song
          in _music.audioLibrary
              .followedBy(_music.favorites)
              .followedBy(_music.history)
              .followedBy(_music.queue)
              .followedBy(
                _music.playlists.entries
                    .where((entry) => entry.key != widget.name)
                    .expand((entry) => entry.value),
              ))
        if (song.playable && seen.add((song.provider, song.id))) song,
    ];
  }

  Future<void> _search(
    String text, {
    bool retry = false,
    bool more = false,
  }) async {
    final query = text.trim();
    if (!retry && !more && _query == query) return;
    _request?.complete();
    final request = Completer<void>();
    setState(() {
      _query = query;
      _error = null;
      if (!more) {
        _next = null;
        _remote.clear();
      }
      _request = query.isEmpty || !_music.repository.youtubeConfigured
          ? null
          : request;
    });
    if (_request == null) return;
    try {
      final page = await _music.repository.searchAll(
        query,
        pageToken: _next,
        refresh: retry,
        abortTrigger: request.future,
      );
      if (request.isCompleted) return;
      _next = page.nextPageToken;
      for (final track in page.allTracks) {
        if (track.isYouTube) _remote[track.id] = track;
      }
    } on Exception catch (error) {
      if (!request.isCompleted) _error = error;
    } finally {
      if (!request.isCompleted) setState(() => _request = null);
    }
  }

  void _finish() {
    if (_selected.isNotEmpty) {
      _music.addPlaylistTracks(
        widget.name!,
        _selected.values.toList(growable: false),
      );
    }
    Navigator.pop(context);
  }

  Future<void> _replace(MusicTrack old, MusicTrack next) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.plReplaceQuestion,
      body:
          '${old.title} — ${old.artist}\n→ ${next.title} — ${musicByline(loc, next)}\n\n${loc.plReplaceHint}',
      confirmLabel: loc.plReplaceAction,
    );
    if (!mounted || !confirmed) return;
    _music.replaceUnavailable(old, next);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final old = widget.replace;
    context.select((MusicController m) => m.playlistsRevision);
    final saved = {
      for (final track in _music.playlists[widget.name] ?? const <MusicTrack>[])
        if (track.playable) (track.provider, track.id),
    };
    final loading = _request != null;
    final fallback = _query.isNotEmpty && _remote.isEmpty && !loading;
    final songs = _query.isEmpty
        ? _library
        : [
            for (final track in PlaylistView(_library, query: _query).tracks)
              if (fallback || track.isNative) track,
            ..._remote.values,
          ];
    final noMatches = _music.repository.youtubeConfigured
        ? loc.musicEmpty
        : loc.musicAudioNoMatches;
    final hasMore = _next != null && _next!.isNotEmpty;
    final canSelect =
        old == null &&
        songs.any((track) => !saved.contains((track.provider, track.id)));
    final allSelected =
        canSelect &&
        songs.every(
          (track) =>
              saved.contains((track.provider, track.id)) ||
              _selected.containsKey((track.provider, track.id)),
        );
    return Scaffold(
      appBar: FluentAppBar(
        title: widget.name ?? loc.plReplace,
        subtitle: _selected.isEmpty
            ? null
            : loc.musicSongCount(_selected.length),
        actions: [
          if (canSelect && songs.length > 1)
            AppIconButton(
              tooltip: allSelected ? loc.plClearSelection : loc.plSelectAll,
              icon: allSelected
                  ? Icons.deselect_rounded
                  : Icons.select_all_rounded,
              onPressed: () => setState(() {
                for (final track in songs) {
                  final key = (track.provider, track.id);
                  if (allSelected) {
                    _selected.remove(key);
                  } else if (!saved.contains(key)) {
                    _selected[key] = track;
                  }
                }
              }),
            ),
          if (old == null)
            TextButton(onPressed: _finish, child: Text(loc.sheetDone)),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                AppSearchField(
                  controller: _input,
                  hint: _music.repository.youtubeConfigured
                      ? loc.musicSearch
                      : loc.musicAudioSearch,
                  onChanged: _search,
                  onSubmitted: _search,
                ),
                Expanded(
                  child: CustomScrollView(
                    key: ValueKey(_query),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (!loading &&
                          (songs.isEmpty || fallback || _error != null))
                        SliverPadding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          sliver: SliverToBoxAdapter(
                            child: NovaFeedback(
                              title: fallback && songs.isNotEmpty
                                  ? loc.musicLocalLibrary
                                  : null,
                              icon: fallback && songs.isNotEmpty
                                  ? NovaIcons.library
                                  : NovaIcons.music,
                              compact: songs.isNotEmpty,
                              error: _error != null,
                              message: _error != null
                                  ? musicErrorMessage(loc, _error)
                                  : _query.isEmpty
                                  ? loc.musicFindForPlaylist
                                  : songs.isEmpty
                                  ? noMatches
                                  : loc.musicAddLocalTracks,
                              actionLabel: _error == null ? null : loc.retry,
                              onAction: _error == null
                                  ? null
                                  : () => _search(
                                      _query,
                                      retry: true,
                                      more: hasMore,
                                    ),
                            ),
                          ),
                        ),
                      SliverPadding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        sliver: SliverList.builder(
                          itemCount: songs.length,
                          itemBuilder: (context, index) {
                            final track = songs[index];
                            final key = (track.provider, track.id);
                            final inList = saved.contains(key);
                            final selected =
                                inList || _selected.containsKey(key);
                            void choose() {
                              _music.preferences.feedback();
                              if (old != null) {
                                _replace(old, track);
                              } else if (inList) {
                                _music.editPlaylist(
                                  widget.name!,
                                  track,
                                  remove: true,
                                );
                              } else {
                                setState(() {
                                  if (selected) {
                                    _selected.remove(key);
                                  } else {
                                    _selected[key] = track;
                                  }
                                });
                              }
                            }

                            return Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: choose,
                                    child: _SongLabel(track),
                                  ),
                                ),
                                AppIconButton(
                                  icon: old != null
                                      ? Icons.find_replace_rounded
                                      : selected
                                      ? Icons.check_circle_rounded
                                      : Icons.add_circle_outline_rounded,
                                  tooltip: old != null
                                      ? loc.plReplaceAction
                                      : selected
                                      ? loc.musicUnsave
                                      : loc.musicAdd,
                                  isSelected: selected,
                                  color: selected
                                      ? context.appColors.accent
                                      : null,
                                  onPressed: choose,
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      if (loading)
                        const SliverToBoxAdapter(
                          child: Center(child: AppLoading()),
                        )
                      else if (hasMore && _error == null)
                        SliverToBoxAdapter(
                          child: TextButton(
                            onPressed: () => _search(_query, more: true),
                            child: Text(loc.loadMore),
                          ),
                        ),
                    ],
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
                  musicByline(AppLocalizations.of(context), track),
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
