part of '../../../ui/pages/music/musicPage.dart';

String _genreName(AppLocalizations loc, MusicGenre genre) => switch (genre) {
  MusicGenre.indonesianPop => loc.discoveryIndonesianPop,
  MusicGenre.internationalPop => loc.discoveryInternationalPop,
  MusicGenre.indonesianIndie => loc.discoveryIndie,
  MusicGenre.alternative => loc.discoveryAlternative,
  MusicGenre.rnb => 'R&B',
  MusicGenre.hipHop => 'Hip-hop',
  MusicGenre.kPop => 'K-pop',
  MusicGenre.jPop => 'J-pop',
  MusicGenre.electronic => loc.discoveryElectronic,
  MusicGenre.rock => 'Rock',
  MusicGenre.soundtrack => loc.discoverySoundtrack,
  MusicGenre.anime => loc.discoveryAnime,
  MusicGenre.chill => loc.discoveryChill,
  MusicGenre.lateNight => loc.musicLateNight,
};

Future<void> _openDiscoveryPreferences(BuildContext context) {
  final music = context.read<MusicController>();
  FocusScope.of(context).unfocus();
  return AppBottomSheet.show<void>(
    context,
    title: AppLocalizations.of(context).discoveryPreferences,
    titleTrailing: Builder(
      builder: (sheet) => AppIconButton(
        tooltip: MaterialLocalizations.of(sheet).closeButtonTooltip,
        icon: Icons.close_rounded,
        onPressed: () => Navigator.of(sheet).pop(),
      ),
    ),
    child: _DiscoveryPreferences(music: music),
  );
}

class _DiscoveryPreferences extends StatelessWidget {
  const _DiscoveryPreferences({required this.music});
  final MusicController music;

  @override
  Widget build(BuildContext context) {
    final taste = music.taste;
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    Widget genres(bool hidden) => Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final genre in MusicGenre.values)
          FilterChip(
            label: Text(
              _genreName(loc, genre),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            selected: hidden ? taste.isHidden(genre) : taste.isFavorite(genre),
            onSelected: (value) => hidden
                ? taste.hideGenre(genre, value)
                : taste.favoriteGenre(genre, value),
          ),
      ],
    );
    return ListenableBuilder(
      listenable: taste,
      builder: (context, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (taste.storageFailed)
            Semantics(
              liveRegion: true,
              child: Text(
                loc.musicSaveError,
                style: type.body.copyWith(color: colors.danger),
              ),
            ),
          FluentSwitchTile(
            title: loc.discoveryUseLibrary,
            description: loc.discoveryUseLibraryHint,
            value: taste.useLibrary,
            onChanged: taste.useLibraryForPicks,
          ),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text(loc.discoveryGenres, style: type.subtitle),
          ),
          const SizedBox(height: AppSpacing.sm),
          genres(false),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text(loc.discoveryHidden, style: type.subtitle),
          ),
          Text(loc.discoveryHiddenHint, style: type.bodySub),
          const SizedBox(height: AppSpacing.sm),
          genres(true),
          const SizedBox(height: AppSpacing.lg),
          if (taste.hasDismissals)
            TextButton(
              onPressed: taste.clearDismissals,
              child: Text(loc.discoveryClearFeedback),
            ),
          TextButton(
            onPressed: () => _clearMusicHistory(context, music),
            child: Text(loc.musicClearHistory),
          ),
          TextButton(
            onPressed: () async {
              final confirm = await AppDialog.confirm(
                context,
                title: loc.discoveryReset,
                body: loc.discoveryResetHint,
                confirmLabel: loc.discoveryReset,
                danger: true,
              );
              if (!confirm || !context.mounted) return;
              taste.reset();
              AppNotification.success(loc.discoveryResetDone);
            },
            child: Text(
              loc.discoveryReset,
              style: type.bodyStrong.copyWith(color: colors.danger),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _clearMusicHistory(
  BuildContext context,
  MusicController music,
) async {
  final loc = AppLocalizations.of(context);
  final clear = await AppDialog.confirm(
    context,
    title: '${loc.musicClearHistory}?',
    body: loc.musicRemoveHistoryHint,
    confirmLabel: loc.stgClear,
    danger: true,
  );
  if (context.mounted && clear) {
    if (await music.clearHistory()) {
      AppNotification.success(loc.musicHistoryRemoved);
    } else {
      AppNotification.error(loc.musicSaveError);
    }
  }
}
