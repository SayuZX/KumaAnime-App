part of '../../../ui/pages/music/musicPage.dart';

class _AudioLibrary extends StatefulWidget {
  const _AudioLibrary({required this.search, required this.wide});

  final TextEditingController search;
  final bool wide;

  @override
  State<_AudioLibrary> createState() => _AudioLibraryState();
}

class _AudioLibraryState extends State<_AudioLibrary> {
  bool _picking = false;
  String? _pickError;

  void _showLibrary() {
    widget.search.clear();
    final loc = AppLocalizations.of(context);
    final count = context.read<MusicController>().audioLibrary.length;
    AppNotification.success(
      '${loc.musicAudioLibrary} · ${loc.musicSongCount(count)}',
    );
  }

  Future<void> _pick() async {
    FocusScope.of(context).unfocus();
    final loc = AppLocalizations.of(context);
    setState(() {
      _picking = true;
      _pickError = null;
    });
    try {
      final tracks = await context.read<MusicController>().pickAudio();
      if (mounted && tracks.isNotEmpty) _showLibrary();
    } on IOException {
      _pickError = loc.musicSaveError;
    } on Exception {
      _pickError = loc.musicPickFailed;
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _addLink() async {
    FocusScope.of(context).unfocus();
    if (_pickError != null) setState(() => _pickError = null);
    final music = context.read<MusicController>();
    final added = await AppBottomSheet.show<bool>(
      context,
      title: AppLocalizations.of(context).musicAddStream,
      child: _StreamForm(music: music),
    );
    if (mounted && added == true) _showLibrary();
  }

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final library = context.select((MusicController m) => m.audioLibrary);
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.search,
      builder: (context, search, _) {
        final tracks = PlaylistView(library, query: search.text).tracks;
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.sm,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(loc.musicLocalLibrary, style: type.title),
                    ),
                    if (library.isEmpty)
                      Text(loc.musicAudioEmpty, style: type.bodySub),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _picking ? null : _pick,
                          icon: _picking
                              ? const AppLoading(size: 18)
                              : const Icon(Icons.audio_file_outlined),
                          label: Text(loc.musicPickAudio),
                        ),
                        TextButton.icon(
                          onPressed: _picking ? null : _addLink,
                          icon: const Icon(Icons.link_rounded),
                          label: Text(loc.musicAddStream),
                        ),
                      ],
                    ),
                    if (_pickError case final error?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: type.bodySub.copyWith(
                            color: context.appColors.danger,
                          ),
                        ),
                      ),
                    if (tracks.isNotEmpty)
                      Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          MusicCollectionPlay(tracks),
                          AppIconButton(
                            tooltip: loc.musicShuffle,
                            icon: NovaIcons.shuffle,
                            onPressed: () =>
                                music.playCollection(tracks, shuffled: true),
                          ),
                          Text(
                            loc.musicSongCount(tracks.length),
                            style: type.bodySub,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            if (tracks.isNotEmpty)
              _Tracks(tracks, wide: widget.wide)
            else if (library.isNotEmpty)
              SliverToBoxAdapter(
                child: NovaFeedback(
                  compact: true,
                  icon: AppIcons.search01,
                  message: loc.musicAudioNoMatches,
                  actionLabel: MaterialLocalizations.of(context)
                      .clearButtonTooltip,
                  onAction: widget.search.clear,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StreamForm extends StatefulWidget {
  const _StreamForm({required this.music});
  final MusicController music;

  @override
  State<_StreamForm> createState() => _StreamFormState();
}

class _StreamFormState extends State<_StreamForm> {
  String _url = '';
  String _title = '';
  bool _saving = false;
  bool _invalid = false;
  bool _failed = false;

  bool get _canSave => !_saving && _title.isNotEmpty && _url.isNotEmpty;

  Future<void> _save() async {
    if (!_canSave) return;
    final route = ModalRoute.of(context)!;
    setState(() {
      _saving = true;
      _invalid = _failed = false;
    });
    try {
      await widget.music.addAudioStream(_url, _title);
      if (mounted && route.isCurrent) {
        Navigator.of(context).pop(true);
        return;
      }
    } on FormatException {
      _invalid = true;
    } on Exception {
      _failed = true;
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        Text(loc.musicStreamHint, style: colors.typography.bodySub),
        TextField(
          enabled: !_saving,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            labelText: loc.musicStreamUrl,
            hintText: 'https://',
            errorText: _invalid ? loc.musicStreamInvalid : null,
            errorMaxLines: 8,
          ),
          onChanged: (value) => setState(() {
            _url = value.trim();
            _invalid = false;
          }),
        ),
        TextField(
          enabled: !_saving,
          maxLength: 160,
          enableIMEPersonalizedLearning: false,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: loc.plTitle),
          onChanged: (value) => setState(() => _title = value.trim()),
          onSubmitted: (_) => _save(),
        ),
        if (_failed)
          Semantics(
            liveRegion: true,
            child: Text(
              loc.musicSaveError,
              style: colors.typography.bodySub.copyWith(color: colors.danger),
            ),
          ),
        OverflowBar(
          spacing: AppSpacing.sm,
          alignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: Text(loc.stgCancel),
            ),
            FilledButton(
              onPressed: _canSave ? _save : null,
              child: _saving
                  ? const AppLoading(size: 18)
                  : Text(loc.accountSave),
            ),
          ],
        ),
      ],
    );
  }
}
