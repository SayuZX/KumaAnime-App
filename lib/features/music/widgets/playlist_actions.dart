part of '../../../ui/pages/music/musicDetailPages.dart';

class _LocalPlaylist extends StatefulWidget {
  const _LocalPlaylist({required this.name, this.artworkTag});
  final String name;
  final Object? artworkTag;

  @override
  State<_LocalPlaylist> createState() => _LocalPlaylistState();
}

enum _Action { duplicate, share, cover, clearCover, delete }

class _LocalPlaylistState extends State<_LocalPlaylist> {
  late String _title = widget.name;
  bool _editing = false;
  bool _searching = false;
  bool _savingCover = false;
  String _query = '';
  PlaylistSort _sort = PlaylistSort.manual;

  Future<void> _rename() async {
    final music = context.read<MusicController>();
    final next = await showCreatePlaylistDialog(context, music, rename: _title);
    if (!mounted || next == null) return;
    music.renamePlaylist(_title, next);
    setState(() => _title = next);
  }

  Future<void> _action(_Action action) async {
    final music = context.read<MusicController>();
    final details = music.playlistDetails;
    final loc = AppLocalizations.of(context);
    final tracks = music.playlists[_title];
    if (tracks == null) return;
    switch (action) {
      case _Action.duplicate:
        final copy = await showCreatePlaylistDialog(context, music);
        if (!mounted || copy == null) return;
        music.createPlaylist(copy, tracks);
        details.duplicateCover(_title, copy);
        AppNotification.success('${loc.musicPlaylists} · $copy');
      case _Action.share:
        final box = context.findRenderObject() as RenderBox?;
        final text = StringBuffer(_title);
        for (final track in tracks) {
          if (!track.isYouTube) continue;
          text.write('\n\n${track.title} — ${track.artist}\n${track.source}');
        }
        try {
          final result = await SharePlus.instance.share(
            ShareParams(
              text: text.toString(),
              sharePositionOrigin: box == null
                  ? null
                  : box.localToGlobal(Offset.zero) & box.size,
            ),
          );
          if (result.status == ShareResultStatus.unavailable) {
            AppNotification.error(loc.plShareFailed);
          }
        } on Exception {
          AppNotification.error(loc.plShareFailed);
        }
      case _Action.cover:
        setState(() => _savingCover = true);
        try {
          final picked = await ImagePicker().pickImage(
            source: ImageSource.gallery,
            maxWidth: 960,
            maxHeight: 960,
            requestFullMetadata: false,
          );
          if (!mounted || picked == null) return;
          final bytes = await picked.readAsBytes();
          if (!mounted) return;
          await details.setCover(_title, bytes);
        } on Exception {
          if (mounted) AppNotification.error(loc.plCoverError);
        } finally {
          if (mounted) setState(() => _savingCover = false);
        }
      case _Action.clearCover:
        await details.removeCover(_title);
      case _Action.delete:
        final confirmed = await AppDialog.confirm(
          context,
          title: loc.musicPlaylistDelete,
          body: _title,
          confirmLabel: loc.dlDelete,
          danger: true,
        );
        if (!mounted || !confirmed) return;
        music.deletePlaylist(_title);
        Navigator.pop(context);
    }
  }

  Widget _controls(
    BuildContext context,
    MusicController music,
    List<MusicTrack> tracks,
  ) {
    final loc = AppLocalizations.of(context);
    final details = music.playlistDetails;
    final favorite = details.isFavorite(_title);
    final options = {
      PlaylistSort.manual: loc.plOrder,
      PlaylistSort.title: loc.plTitle,
      PlaylistSort.artist: loc.plArtist,
      PlaylistSort.newest: loc.plLatest,
      PlaylistSort.oldest: loc.plOldest,
    };
    return Column(
      children: [
        if (details.storageFailed)
          Text(
            loc.musicSaveError,
            style: context.appColors.typography.bodySub.copyWith(
              color: context.appColors.danger,
            ),
          ),
        if (!_editing)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              AppIconButton(
                icon: favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                tooltip: favorite ? loc.musicUnfavorite : loc.musicFavorite,
                isSelected: favorite,
                color: favorite ? context.appColors.accent : null,
                onPressed: () => details.toggleFavorite(_title),
              ),
              if (tracks.isNotEmpty || _searching)
                AppIconButton(
                  icon: _searching ? Icons.close_rounded : AppIcons.search01,
                  tooltip: _searching ? loc.stgCancel : loc.plSearch,
                  isSelected: _searching,
                  onPressed: () => setState(() {
                    _searching = !_searching;
                    _query = '';
                  }),
                ),
              if (tracks.length > 1)
                TextButton.icon(
                  onPressed: () async {
                    final next = await AppBottomSheet.choose(
                      context,
                      title: loc.plSort,
                      choices: options,
                      selected: _sort,
                    );
                    if (mounted && next != null) setState(() => _sort = next);
                  },
                  icon: const Icon(Icons.sort_rounded),
                  label: Text(
                    _sort == PlaylistSort.manual ? loc.plSort : options[_sort]!,
                  ),
                ),
            ],
          ),
        if (_searching)
          AppSearchField(
            autofocus: true,
            hint: loc.plSearch,
            margin: EdgeInsets.zero,
            debounce: Duration.zero,
            onChanged: (value) => setState(() => _query = value),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final loc = AppLocalizations.of(context);
    final details = music.playlistDetails;
    context.select((MusicController m) => m.playlistsRevision);
    final tracks = music.playlists[_title] ?? const <MusicTrack>[];
    final view = PlaylistView(tracks, query: _query, sort: _sort);
    return ListenableBuilder(
      listenable: details,
      builder: (context, _) => _MusicDetail(
        title: _title,
        local: true,
        tracks: tracks,
        view: view,
        editing: _editing,
        artworkTag: widget.artworkTag,
        controls: _controls(context, music, tracks),
        actions: [
          if (_editing || tracks.isNotEmpty)
            AppIconButton(
              icon: _editing ? Icons.done_rounded : Icons.edit_note_rounded,
              tooltip: _editing ? loc.sheetDone : loc.msgEdit,
              isSelected: _editing,
              onPressed: () => setState(() {
                _editing = !_editing;
                _sort = PlaylistSort.manual;
                _searching = false;
                _query = '';
              }),
            ),
          AppIconButton(
            tooltip: loc.musicPlaylistRename,
            icon: AppIcons.edit02,
            onPressed: _savingCover ? null : _rename,
          ),
          if (_savingCover)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            PopupMenuButton<_Action>(
              tooltip: loc.plOptions,
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: _action,
              itemBuilder: (_) => [
                PopupMenuItem(value: _Action.cover, child: Text(loc.plCover)),
                if (details.cover(_title) != null)
                  PopupMenuItem(
                    value: _Action.clearCover,
                    child: Text(loc.plClearCover),
                  ),
                PopupMenuItem(
                  value: _Action.duplicate,
                  child: Text(loc.plCopy),
                ),
                if (tracks.any((track) => track.isYouTube))
                  PopupMenuItem(value: _Action.share, child: Text(loc.plShare)),
                PopupMenuItem(
                  value: _Action.delete,
                  child: Text(
                    loc.dlDelete,
                    style: TextStyle(color: context.appColors.danger),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Private playlist artwork must not enter FluentPoster's disk cache. Evict
/// even the transient Flutter image entry as soon as the account view closes.
class MusicAccountCover extends StatefulWidget {
  const MusicAccountCover({super.key, required this.url, required this.size});
  final String url;
  final double size;

  @override
  State<MusicAccountCover> createState() => _MusicAccountCoverState();
}

class _MusicAccountCoverState extends State<MusicAccountCover> {
  NetworkImage? _image;

  @override
  void didUpdateWidget(MusicAccountCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url) _clear();
  }

  void _clear() {
    unawaited(_image?.evict());
    _image = null;
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: context.appColors.layerAlt,
      child: const Center(child: Icon(Icons.queue_music_rounded)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: SizedBox.square(
        dimension: widget.size,
        child: widget.url.isEmpty
            ? fallback
            : Image(
                image: _image ??= NetworkImage(widget.url),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
