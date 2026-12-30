part of '../../../ui/pages/music/musicFullPlayer.dart';

class _QueuePane extends StatefulWidget {
  const _QueuePane(this.music, {required this.external});
  final bool external;
  final MusicController music;

  @override
  State<_QueuePane> createState() => _QueuePaneState();
}

class _QueuePaneState extends State<_QueuePane> {
  bool _related = false;

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    context.select(
      (MusicController m) =>
          (m.index, m.shuffle, m.queueRevision, m.hasUpcoming),
    );
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final id = Localizations.localeOf(context).languageCode == 'id';
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (final related in [false, true])
                Semantics(
                  selected: _related == related,
                  child: TextButton(
                    onPressed: () => setState(() => _related = related),
                    child: Text(
                      related ? loc.imRelated : loc.musicQueue,
                      style: context.appColors.typography.bodyStrong.copyWith(
                        color: _related == related
                            ? colors.accent
                            : colors.textSub,
                      ),
                    ),
                  ),
                ),
              if (!_related) ...[
                if (music.shuffle)
                  IconButton(
                    tooltip: id
                        ? 'Matikan acak untuk mengurutkan'
                        : 'Turn off shuffle to reorder',
                    icon: Icon(Icons.shuffle_rounded, color: colors.accent),
                    onPressed: music.toggleShuffle,
                  ),
                IconButton(
                  tooltip: id ? 'Simpan antrean' : 'Save queue',
                  icon: const Icon(Icons.playlist_add_rounded),
                  onPressed: () async {
                    final queue = List<MusicTrack>.of(music.queue);
                    final name = await showCreatePlaylistDialog(context, music);
                    if (!context.mounted || name == null) return;
                    music.createPlaylist(name, queue);
                    AppNotification.success(
                      id ? 'Antrean disimpan ke $name' : 'Queue saved to $name',
                    );
                  },
                ),
              ],
              if (!_related && music.hasUpcoming)
                TextButton(
                  onPressed: music.clearUpNext,
                  child: Text(loc.stgClear),
                ),
            ],
          ),
        ),
        Expanded(
          child: _related
              ? _RelatedTracks(music)
              : DragBoundary(
                  child: ReorderableListView.builder(
                    dragBoundaryProvider: DragBoundary.forRectOf,
                    buildDefaultDragHandles: false,
                    onReorderStart: (_) => music.preferences.feedback(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    itemCount: music.queue.length,
                    onReorderItem: (from, to) {
                      if (!music.shuffle) {
                        music.reorderQueue(from, from < to ? to + 1 : to);
                      }
                    },
                    itemBuilder: (context, i) {
                      final item = music.queue[i];
                      final active = i == music.index;
                      final VoidCallback toggle = widget.external
                          ? () => openTrackSource(context, item)
                          : music.toggle;
                      return Dismissible(
                        key: ObjectKey(item),
                        direction: active
                            ? DismissDirection.none
                            : DismissDirection.endToStart,
                        resizeDuration: null,
                        confirmDismiss: (_) async {
                          final at = music.queue.indexOf(item);
                          return at >= 0 && at != music.index;
                        },
                        onDismissed: (_) =>
                            music.remove(music.queue.indexOf(item)),
                        background: Container(
                          alignment: AlignmentDirectional.centerEnd,
                          padding: const EdgeInsetsDirectional.only(end: 16),
                          color: colors.dangerSoft,
                          child: AppIcon(
                            Icons.delete_outline_rounded,
                            color: colors.danger,
                          ),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsetsDirectional.only(
                            start: 8,
                          ),
                          selected: active,
                          selectedTileColor: colors.layerAlt,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          leading: TrackCover(item, size: 42),
                          title: Text(
                            item.title,
                            style: context.appColors.typography.bodyStrong
                                .copyWith(
                                  color: active ? colors.accent : colors.text,
                                ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            item.seconds > 0
                                ? '${item.artist} · ${musicTime(item.seconds)}'
                                : item.artist,
                            style: context.appColors.typography.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (active)
                                _QueuePlayback(
                                  toggle,
                                  external: widget.external,
                                )
                              else
                                AppIconButton(
                                  icon: Icons.close_rounded,
                                  iconSize: 16,
                                  color: colors.textSub,
                                  tooltip: loc.musicRemove,
                                  onPressed: () => music.remove(i),
                                ),
                              if (!music.shuffle)
                                ReorderableDragStartListener(
                                  index: i,
                                  child: SizedBox.square(
                                    dimension: 48,
                                    child: Center(
                                      child: AppIcon(
                                        Icons.drag_handle_rounded,
                                        color: colors.textSub,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          onTap: active ? toggle : () => music.skipTo(i),
                          onLongPress: () =>
                              showTrackContextSheet(context, music, item),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class _QueuePlayback extends StatelessWidget {
  const _QueuePlayback(this.toggle, {required this.external});
  final VoidCallback toggle;
  final bool external;

  @override
  Widget build(BuildContext context) {
    final (playing, failed) = context.select(
      (MusicController m) => (m.playing || m.loading, m.failed),
    );
    final loc = AppLocalizations.of(context);
    return AppIconButton(
      tooltip: external
          ? loc.musicWatchYouTube
          : failed
          ? loc.retry
          : playing
          ? loc.dlPause
          : loc.musicPlay,
      icon: external
          ? Icons.open_in_new_rounded
          : failed
          ? Icons.refresh_rounded
          : playing
          ? Icons.pause_rounded
          : Icons.play_arrow_rounded,
      color: context.appColors.accent,
      onPressed: toggle,
    );
  }
}

class _QueueAction extends StatelessWidget {
  const _QueueAction(this.music, this.item);
  final MusicController music;
  final MusicTrack item;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final queued = music.queue.any((t) => t.id == item.id);
    return AppIconButton(
      icon: queued
          ? Icons.playlist_add_check_rounded
          : Icons.playlist_add_rounded,
      tooltip: queued ? loc.musicQueue : loc.musicEnqueue,
      onPressed: queued ? null : () => music.append(item),
    );
  }
}

class _RelatedTracks extends StatelessWidget {
  const _RelatedTracks(this.music);
  final MusicController music;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        music.relatedNotifier,
        music.relatedLoadingNotifier,
      ]),
      builder: (context, _) {
        final related = music.relatedNotifier.value;
        if (related.isEmpty) {
          return Center(
            child: music.relatedLoadingNotifier.value
                ? const AppLoading()
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          loc.musicNoRelated,
                          style: context.appColors.typography.bodySub,
                        ),
                        TextButton.icon(
                          onPressed: music.refreshRelated,
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(loc.retry),
                        ),
                      ],
                    ),
                  ),
          );
        }
        return ListView.builder(
          itemCount: related.length,
          itemBuilder: (context, i) {
            final item = related[i];
            return ListTile(
              leading: TrackCover(item, size: 42),
              title: Text(
                item.title,
                style: context.appColors.typography.bodyStrong,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                item.artist,
                style: context.appColors.typography.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _QueueAction(music, item),
              onTap: () => music.start(related, i),
            );
          },
        );
      },
    );
  }
}
