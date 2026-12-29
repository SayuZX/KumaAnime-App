part of 'music_settings.dart';

class _SettingControl extends StatelessWidget {
  const _SettingControl({
    super.key,
    required this.setting,
    required this.preview,
    required this.music,
    required this.id,
  });

  final _Setting setting;
  final ValueNotifier<(_Setting, double)?>? preview;
  final MusicController music;
  final bool id;

  String get title => setting.title.text(id);
  String? get summary => setting.summary?.text(id);

  @override
  Widget build(BuildContext context) {
    final prefs = music.preferences;
    final Listenable? source = switch (setting) {
      _Setting.style ||
      _Setting.background ||
      _Setting.speed ||
      _Setting.autoplay ||
      _Setting.clearHistory => music,
      _Setting.clearCache => Listenable.merge([music, prefs]),
      _Setting.equalizer => null,
      _ => prefs,
    };
    if (source == null) return _control(context);
    return ListenableBuilder(
      listenable: source,
      builder: (context, _) => _control(context),
    );
  }

  Widget _control(BuildContext context) {
    final prefs = music.preferences;
    Widget toggle(bool value, ValueChanged<bool> update) => FluentSwitchTile(
      title: title,
      description: summary,
      value: value,
      onChanged: update,
    );
    Widget slider({
      required Object icon,
      required double value,
      required double min,
      required double max,
      required int divisions,
      required String Function(double) format,
      required ValueChanged<double> commit,
    }) => _SliderSetting(
      title: title,
      description: summary,
      icon: icon,
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      format: format,
      commit: commit,
      onPreview: preview == null
          ? null
          : (v) => preview!.value = v == null ? null : (setting, v),
    );

    return switch (setting) {
      _Setting.style => _choices(
        _styles.keys,
        music.playerStyle,
        (style) => _styles[style]!.text(id),
        music.setPlayerStyle,
      ),
      _Setting.fullBleed => toggle(prefs.fullBleed, (v) => prefs.fullBleed = v),
      _Setting.artworkScale => slider(
        icon: AppIcons.image02,
        value: prefs.artworkScale,
        min: .6,
        max: 1,
        divisions: 8,
        format: _percent,
        commit: (v) => prefs.artworkScale = v,
      ),
      _Setting.artworkMotion => _choices(
        const [0, 1, 2],
        prefs.artworkMotion,
        (v) => _motions[v].text(id),
        (v) => prefs.artworkMotion = v,
      ),
      _Setting.crossfade => _choices(
        MusicPreferences.crossfadeOptions,
        prefs.crossfadeSeconds,
        (v) => v == 0 ? _motions.first.text(id) : (id ? '$v dtk' : '$v s'),
        (v) => prefs.crossfadeSeconds = v,
      ),
      _Setting.background => _choices(
        _backgrounds.keys,
        music.backgroundStyle,
        (value) => _backgrounds[value]!.text(id),
        music.setBackgroundStyle,
      ),
      _Setting.compactMini => toggle(
        prefs.compactMini,
        (v) => prefs.compactMini = v,
      ),
      _Setting.syncTheme => toggle(prefs.syncTheme, (v) => prefs.syncTheme = v),
      _Setting.dynamicColors => toggle(
        prefs.dynamicColors,
        (v) => prefs.dynamicColors = v,
      ),
      _Setting.animatedBackground => toggle(
        prefs.animatedBackground,
        (v) => prefs.animatedBackground = v,
      ),
      _Setting.blur => slider(
        icon: AppIcons.image01,
        value: prefs.blur,
        min: 0,
        max: 40,
        divisions: 40,
        format: (v) => '${v.round()}',
        commit: (v) => prefs.blur = v,
      ),
      _Setting.lyricsScale => slider(
        icon: AppIcons.subtitle,
        value: prefs.lyricsScale,
        min: .8,
        max: 1.6,
        divisions: 16,
        format: _percent,
        commit: (v) => prefs.lyricsScale = v,
      ),
      _Setting.centeredLyrics => toggle(
        prefs.centeredLyrics,
        (v) => prefs.centeredLyrics = v,
      ),
      _Setting.boldLyrics => toggle(
        prefs.boldLyrics,
        (v) => prefs.boldLyrics = v,
      ),
      _Setting.wavySeek => toggle(prefs.wavySeek, (v) => prefs.wavySeek = v),
      _Setting.scrubLyrics => toggle(
        prefs.scrubLyrics,
        (v) => prefs.scrubLyrics = v,
      ),
      _Setting.remainingTime => toggle(
        prefs.remainingTime,
        (v) => prefs.remainingTime = v,
      ),
      _Setting.windDown => toggle(prefs.windDown, (v) => prefs.windDown = v),
      _Setting.normalize => toggle(prefs.normalize, (v) => prefs.normalize = v),
      _Setting.preloadNext => toggle(
        prefs.preloadNext,
        (v) => prefs.preloadNext = v,
      ),
      _Setting.resumeOnFocus => toggle(
        prefs.resumeOnFocus,
        (v) => prefs.resumeOnFocus = v,
      ),
      _Setting.autoplay => toggle(music.autoplay, music.setAutoplay),
      _Setting.resumeSession => toggle(
        prefs.resumeSession,
        (v) => prefs.resumeSession = v,
      ),
      _Setting.speed => _choices(music.speeds, music.speed, (rate) {
        final number = rate == rate.round() ? '${rate.round()}' : '$rate';
        return '${id ? number.replaceFirst('.', ',') : number}×';
      }, music.setSpeed),
      _Setting.skipSilence => toggle(
        prefs.skipSilence,
        (v) => prefs.skipSilence = v,
      ),
      _Setting.pauseOnDisconnect => toggle(
        prefs.pauseOnDisconnect,
        (v) => prefs.pauseOnDisconnect = v,
      ),
      _Setting.equalizer => FluentNavTile(
        icon: AppIcons.audioWave01,
        title: title,
        description: summary,
        onTap: () async {
          final opened = await AndroidMusicAudio.openEqualizer();
          if (!opened && context.mounted) {
            AppNotification.error(
              id
                  ? 'Ekualiser tidak dapat dibuka.'
                  : 'Could not open the equalizer.',
            );
          }
        },
      ),
      _Setting.swipeTracks => toggle(
        prefs.swipeTracks,
        (v) => prefs.swipeTracks = v,
      ),
      _Setting.swipeMinimize => toggle(
        prefs.swipeMinimize,
        (v) => prefs.swipeMinimize = v,
      ),
      _Setting.swipeQueue => toggle(
        prefs.swipeQueue,
        (v) => prefs.swipeQueue = v,
      ),
      _Setting.doubleTapFavorite => toggle(
        prefs.doubleTapFavorite,
        (v) => prefs.doubleTapFavorite = v,
      ),
      _Setting.haptics => toggle(prefs.haptics, (v) {
        prefs.haptics = v;
        if (v) prefs.feedback();
      }),
      _Setting.sensitivity => slider(
        icon: AppIcons.touch01,
        value: prefs.sensitivity,
        min: .5,
        max: 2,
        divisions: 15,
        format: _percent,
        commit: (v) => prefs.sensitivity = v,
      ),
      _Setting.dataSaver => toggle(prefs.dataSaver, (v) => prefs.dataSaver = v),
      _Setting.wifiSaver => toggle(prefs.wifiSaver, (v) => prefs.wifiSaver = v),
      _Setting.meteredSaver => toggle(
        prefs.meteredSaver,
        (v) => prefs.meteredSaver = v,
      ),
      _Setting.cacheLimit => _choices(
        const [32, 96, 192],
        prefs.cacheLimit,
        (limit) => '$limit',
        (limit) => prefs.cacheLimit = limit,
      ),
      _Setting.clearCache => _ClearCache(music: music, title: title, id: id),
      _Setting.listenHistory => toggle(
        prefs.listenHistory,
        (v) => prefs.listenHistory = v,
      ),
      _Setting.clearHistory => _historyAction(context),
    };
  }

  static String _percent(double value) => '${(value * 100).round()}%';

  Widget _choices<T>(
    Iterable<T> options,
    T selected,
    String Function(T) label,
    ValueChanged<T> update,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FluentTile(title: title, description: summary),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final option in options)
              FluentChip(
                label: label(option),
                selected: option == selected,
                icon: option == selected ? AppIcons.tick02 : null,
                onTap: () => update(option),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _historyAction(BuildContext context) {
    final count = music.history.length;
    return FluentTile(
      icon: AppIcons.delete02,
      iconColor: context.appColors.danger,
      title: title,
      description: id
          ? '$count lagu'
          : count == 1
          ? '1 song'
          : '$count songs',
      enabled: count > 0 || music.playCounts.isNotEmpty,
      onTap: () async {
        final clear = await AppDialog.confirm(
          context,
          title: '$title?',
          body: id
              ? 'Riwayat dan jumlah pemutaran di perangkat ini akan dihapus. Favorit dan daftar putar tetap tersimpan.'
              : 'This removes your history and play counts on this device. Favorites and playlists will stay.',
          confirmLabel: id ? 'Hapus' : 'Clear',
          cancelLabel: id ? 'Batal' : 'Cancel',
          danger: true,
        );
        if (!clear || !context.mounted) return;
        music.clearHistory();
        AppNotification.success(
          id ? 'Riwayat dengar dihapus.' : 'Listening history cleared.',
        );
      },
    );
  }
}

class _ClearCache extends StatefulWidget {
  const _ClearCache({
    required this.music,
    required this.title,
    required this.id,
  });

  final MusicController music;
  final String title;
  final bool id;

  @override
  State<_ClearCache> createState() => _ClearCacheState();
}

class _ClearCacheState extends State<_ClearCache> {
  bool _clearing = false;

  Future<void> _clear() async {
    final id = widget.id;
    setState(() => _clearing = true);
    try {
      await widget.music.clearMusicCache();
      if (mounted)
        AppNotification.success(id ? 'Cache dihapus.' : 'Cache cleared.');
    } on Exception {
      if (mounted)
        AppNotification.error(
          id ? 'Cache tidak dapat dihapus.' : 'Could not clear cache.',
        );
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.music.cacheEntries;
    final limit = widget.music.preferences.cacheLimit;
    return FluentTile(
      icon: AppIcons.eraser,
      title: widget.title,
      description: widget.id
          ? '$count dari $limit entri'
          : '$count of $limit entries',
      enabled: !_clearing,
      trailing: _clearing
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      onTap: _clear,
    );
  }
}

// Keep drag previews local so a single adjustment writes only once to storage.
class _SliderSetting extends StatefulWidget {
  const _SliderSetting({
    required this.title,
    required this.description,
    required this.icon,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.commit,
    required this.onPreview,
  });

  final String title;
  final String? description;
  final Object icon;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> commit;
  final ValueChanged<double?>? onPreview;

  @override
  State<_SliderSetting> createState() => _SliderSettingState();
}

class _SliderSettingState extends State<_SliderSetting> {
  double? _preview;

  @override
  Widget build(BuildContext context) {
    final value = _preview ?? widget.value;
    return MergeSemantics(
      child: FluentSliderTile(
        title: widget.title,
        description: widget.description,
        icon: widget.icon,
        value: value,
        valueLabel: widget.format(value),
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        onChanged: (value) {
          setState(() => _preview = value);
          widget.onPreview?.call(value);
        },
        onChangeEnd: (value) {
          setState(() => _preview = null);
          widget.commit(value);
          widget.onPreview?.call(null);
        },
      ),
    );
  }
}
