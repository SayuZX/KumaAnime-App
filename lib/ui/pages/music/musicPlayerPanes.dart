part of 'musicFullPlayer.dart';

class _PaneBar extends StatelessWidget {
  const _PaneBar(this.pane, this.select);
  final _Pane pane;
  final ValueChanged<_Pane> select;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    final queue = pane == _Pane.queue;
    final (count, shuffle, repeat, autoplay) = context.select(
      (MusicController m) => (
        m.queue.length,
        queue && m.shuffle,
        queue ? m.repeat : 0,
        queue && m.autoplay,
      ),
    );
    final youtube = music.current?.isYouTube == true;
    final motion = !AppAnimations.disabled(context);
    final fill = colors.text.withValues(alpha: .14);
    Widget icon(
      IconData glyph,
      String label,
      VoidCallback press, {
      bool active = false,
    }) => IconButton(
      tooltip: label,
      isSelected: active,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
        backgroundColor: active ? colors.text : Colors.transparent,
      ),
      onPressed: press,
      icon: Icon(
        glyph,
        size: 24,
        color: active ? colors.background : colors.text,
      ),
    );
    Widget toggle(_Pane target, IconData glyph, String label) => icon(
      glyph,
      label,
      () => select(target == pane ? _Pane.player : target),
      active: pane == target,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final narrow = bounds.maxWidth < 264;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  toggle(_Pane.lyrics, Icons.lyrics_outlined, loc.musicLyrics),
                  Flexible(
                    child: AnimatedContainer(
                      duration: motion
                          ? const Duration(milliseconds: 440)
                          : Duration.zero,
                      curve: const Cubic(.2, 0, 0, 1),
                      height: 52,
                      width: queue ? 180 : 188,
                      decoration: BoxDecoration(
                        color: queue ? colors.layer : fill,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(30),
                        child: AnimatedSwitcher(
                          duration: motion
                              ? AppAnimations.normal
                              : Duration.zero,
                          child: SingleChildScrollView(
                            key: ValueKey(queue),
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: math.max(
                                144.0,
                                math.min(
                                  queue ? 180.0 : 188.0,
                                  bounds.maxWidth - 96,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  if (queue) ...[
                                    icon(
                                      Icons.shuffle_rounded,
                                      loc.musicShuffle,
                                      music.toggleShuffle,
                                      active: shuffle,
                                    ),
                                    if (youtube)
                                      icon(
                                        Icons.all_inclusive_rounded,
                                        autoplay
                                            ? loc.musicAutoplay
                                            : loc.musicAutoplayOff,
                                        () => music.setAutoplay(!autoplay),
                                        active: autoplay,
                                      ),
                                    icon(
                                      repeat == 1
                                          ? Icons.repeat_one_rounded
                                          : Icons.repeat_rounded,
                                      [
                                        loc.musicOff,
                                        loc.musicOne,
                                        loc.musicAll,
                                      ][repeat],
                                      music.cycleRepeat,
                                      active: repeat != 0,
                                    ),
                                  ] else ...[
                                    ValueListenableBuilder<SleepTimerState>(
                                      valueListenable: music.sleepTimer,
                                      builder: (_, timer, _) => icon(
                                        Icons.bedtime_outlined,
                                        loc.musicSleepTimer,
                                        () =>
                                            showSleepTimerSheet(context, music),
                                        active: timer.active,
                                      ),
                                    ),
                                    if (!narrow) _divider(colors),
                                    icon(
                                      Icons.tune_rounded,
                                      loc.musicPreferencesTitle,
                                      () => openMusicSettings(context, music),
                                    ),
                                    if (!narrow) _divider(colors),
                                    icon(
                                      Icons.playlist_add_rounded,
                                      loc.musicAdd,
                                      () {
                                        final track = music.current;
                                        if (track != null)
                                          showPlaylistPickerSheet(
                                            context,
                                            music,
                                            track,
                                          );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  toggle(
                    _Pane.queue,
                    Icons.queue_music_rounded,
                    '${loc.musicUpNext} ($count)',
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _divider(AppColors colors) => Container(
    width: 1,
    height: 22,
    color: colors.text.withValues(alpha: .16),
  );
}

class _LyricPreview extends StatelessWidget {
  const _LyricPreview(this.music, this.open, this.lyrics);
  final MusicController music;
  final VoidCallback open;
  final LyricsData lyrics;

  @override
  Widget build(BuildContext context) {
    final offset = context.select((MusicController m) => m.lyricsOffsetMs);
    return ListenableBuilder(
      listenable: music.preferences,
      builder: (context, _) {
        final prefs = music.preferences;
        final style = context.appColors.typography.bodySub.copyWith(
          fontSize: 16,
          fontWeight: prefs.boldLyrics ? FontWeight.w800 : FontWeight.w600,
        );
        Widget preview(String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text.isEmpty ? '•••' : text,
                semanticsLabel: text.isEmpty
                    ? AppLocalizations.of(context).musicLyrics
                    : null,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: prefs.centeredLyrics
                    ? TextAlign.center
                    : TextAlign.start,
                style: style.copyWith(color: context.appColors.text),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.appColors.textSub,
              size: 17,
            ),
          ],
        );
        return TextButton(
          onPressed: open,
          style: TextButton.styleFrom(
            alignment: prefs.centeredLyrics
                ? Alignment.center
                : AlignmentDirectional.centerStart,
            minimumSize: const Size.fromHeight(48),
            padding: EdgeInsets.zero,
          ),
          child: lyrics.isSynced
              ? ValueListenableBuilder<int>(
                  valueListenable: music.position,
                  builder: (context, ms, _) {
                    final i = lyrics.activeLineIndex(ms, offsetMs: offset);
                    return preview(i < 0 ? '' : lyrics.syncedLines[i].text);
                  },
                )
              : preview(lyrics.plainLyrics),
        );
      },
    );
  }
}

class _LyricsPane extends StatefulWidget {
  const _LyricsPane(this.music, {super.key});
  final MusicController music;

  @override
  State<_LyricsPane> createState() => _LyricsPaneState();
}

class _LyricsPaneState extends State<_LyricsPane> {
  bool _lookedUp = false;

  @override
  Widget build(BuildContext context) {
    final music = widget.music;
    final native = music.current?.isNative == true;
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        music.lyricsNotifier,
        music.lyricsLoadingNotifier,
        music.preferences,
      ]),
      builder: (context, _) {
        final lyrics = music.lyricsNotifier.value;
        if (lyrics == null && music.lyricsLoadingNotifier.value) {
          return const Center(child: AppLoading());
        }
        if (lyrics == null || lyrics.isEmpty) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!native || _lookedUp)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        loc.musicNoLyrics,
                        textAlign: TextAlign.center,
                        style: context.appColors.typography.bodyStrong,
                      ),
                    ),
                  if (native)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Text(
                        loc.musicLyricsPrivacy,
                        textAlign: TextAlign.center,
                        style: context.appColors.typography.bodySub,
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () {
                      if (music.lyricsLoadingNotifier.value) return;
                      setState(() => _lookedUp = true);
                      music.refreshLyrics();
                    },
                    icon: AppIcon(
                      native && !_lookedUp
                          ? Icons.search_rounded
                          : Icons.refresh_rounded,
                    ),
                    label: Text(
                      native && !_lookedUp ? loc.musicFindLyrics : loc.retry,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (lyrics.instrumental) {
          return Center(child: Text(loc.musicInstrumental));
        }
        final offset = music.lyricsOffsetMs;
        final prefs = music.preferences;
        final id = Localizations.localeOf(context).languageCode == 'id';
        final align = prefs.centeredLyrics ? TextAlign.center : TextAlign.start;
        final style = context.appColors.typography.title.copyWith(
          fontFamily: Theme.of(context).textTheme.titleLarge?.fontFamily,
          fontSize: (lyrics.isSynced ? 28 : 22) * prefs.lyricsScale,
          fontWeight: prefs.boldLyrics
              ? FontWeight.w800
              : lyrics.isSynced
              ? FontWeight.w700
              : FontWeight.w500,
          height: 1.35,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      lyrics.isSynced
                          ? lyrics.source
                          : '${lyrics.source} · ${id ? 'Lirik tidak tersinkron' : 'Unsynced lyrics'}',
                      style: context.appColors.typography.caption,
                      maxLines: lyrics.isSynced ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (lyrics.isSynced) ...[
                    AppIconButton(
                      tooltip: loc.musicLyricsLater,
                      icon: Icons.remove_circle_outline,
                      onPressed: offset <= -5000
                          ? null
                          : () => music.setLyricsOffset(offset - 250),
                    ),
                    Flexible(
                      child: Text(
                        '${offset >= 0 ? '+' : ''}${(offset / 1000).toStringAsFixed(2)}s',
                        style: context.appColors.typography.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    AppIconButton(
                      tooltip: loc.musicLyricsEarlier,
                      icon: Icons.add_circle_outline,
                      onPressed: offset >= 5000
                          ? null
                          : () => music.setLyricsOffset(offset + 250),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: lyrics.isSynced
                  ? _SyncedLines(music, lyrics, style, align)
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.xxl),
                      child: Text(
                        lyrics.plainLyrics,
                        textAlign: align,
                        style: style.copyWith(height: 1.65),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
