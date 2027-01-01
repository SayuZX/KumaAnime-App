part of '../../../ui/pages/music/musicFullPlayer.dart';

class _Transport extends StatelessWidget {
  const _Transport(this.music, {this.compact = false});
  final bool compact;
  final MusicController music;

  @override
  Widget build(BuildContext context) {
    final (playing, loading, failed, shuffle, repeat) = context.select(
      (MusicController m) =>
          (m.playing, m.loading, m.failed, m.shuffle, m.repeat),
    );
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    VoidCallback tap(VoidCallback action) => () {
      music.preferences.feedback();
      action();
    };
    Widget skip(IconData icon, String label, VoidCallback command) =>
        IconButton(
          tooltip: label,
          onPressed: tap(command),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            padding: EdgeInsets.zero,
          ),
          icon: Icon(icon, size: compact ? 36 : 40, color: colors.text),
        );
    Widget mode(
      IconData icon,
      String label,
      bool selected,
      VoidCallback action,
    ) => AppIconButton(
      icon: icon,
      tooltip: label,
      isSelected: selected,
      color: selected ? colors.background : colors.textSub,
      backgroundColor: selected ? colors.text : null,
      onPressed: tap(action),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final modes = bounds.maxWidth >= (compact ? 256 : 272);
        return SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (modes)
                mode(
                  Icons.shuffle_rounded,
                  loc.musicShuffle,
                  shuffle,
                  music.toggleShuffle,
                ),
              skip(
                Icons.skip_previous_rounded,
                loc.musicPrevious,
                music.previous,
              ),
              IconButton(
                tooltip: failed
                    ? loc.retry
                    : playing || loading
                    ? loc.dlPause
                    : loc.musicPlay,
                style: IconButton.styleFrom(
                  minimumSize: Size.square(compact ? 64 : 76),
                  backgroundColor: colors.text,
                  foregroundColor: colors.background,
                  shape: const CircleBorder(),
                  padding: EdgeInsets.zero,
                ),
                onPressed: tap(music.toggle),
                icon: failed
                    ? Icon(
                        Icons.refresh_rounded,
                        size: 32,
                        color: colors.background,
                      )
                    : loading
                    ? AppLoading(size: 28, color: colors.background)
                    : MusicPlayGlyph(
                        pausing: playing,
                        size: compact ? 36 : 44,
                        color: colors.background,
                      ),
              ),
              skip(Icons.skip_next_rounded, loc.musicNext, music.next),
              if (modes)
                mode(
                  repeat == 1 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                  [loc.musicOff, loc.musicOne, loc.musicAll][repeat],
                  repeat != 0,
                  music.cycleRepeat,
                ),
            ],
          ),
        );
      },
    );
  }
}
