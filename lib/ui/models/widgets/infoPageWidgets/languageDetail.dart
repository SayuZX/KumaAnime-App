import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';

class LanguageHero extends StatelessWidget {
  const LanguageHero({
    super.key,
    required this.detail,
    required this.banner,
    required this.watchLabel,
    required this.lastWatched,
    required this.onPlay,
    required this.onEpisodes,
  });

  final SubIndoAnimeDetail detail;
  final String? banner;
  final String watchLabel;
  final int? lastWatched;
  final ValueChanged<int> onPlay;
  final VoidCallback onEpisodes;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final episodes = detail.episodeList;
    final series = !detail.isMovie && episodes.length > 1;
    final resume = series && lastWatched != null
        ? episodes.indexWhere((episode) => episode.episodeNumber == lastWatched)
        : -1;
    return DetailHero(
      title: detail.title,
      subtitle: detail.japanese,
      poster: detail.poster,
      banner: banner,
      rating: detail.score,
      metadata: [
        detail.type,
        detail.status,
        if (detail.episodes?.isNotEmpty ?? false) loc.sidEpisodesCount(detail.episodes!),
        detail.duration,
      ],
      actions: Row(children: [
        Expanded(
          child: AppButton.primary(
            icon: Icons.play_arrow_rounded,
            label: episodes.isEmpty ? loc.wsNoEpisodesFound
                : detail.isMovie ? loc.watchMovie
                : resume >= 0 ? loc.adContinueEpisode(episodes[resume].episodeNumber) : watchLabel,
            expand: true,
            onPressed: episodes.isEmpty ? null : () => onPlay(resume >= 0 ? resume : 0),
          ),
        ),
        if (series) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: loc.langEpisodes,
            style: IconButton.styleFrom(backgroundColor: palette.layer,
                foregroundColor: palette.text, minimumSize: const Size.square(48)),
            icon: const Icon(Icons.playlist_play_rounded),
            onPressed: onEpisodes,
          ),
        ],
      ]),
    );
  }
}

class LanguageEpisodes extends StatelessWidget {
  const LanguageEpisodes({
    super.key,
    required this.detail,
    required this.watched,
    required this.lastWatched,
    required this.onPlay,
    required this.onEpisodes,
  });

  final SubIndoAnimeDetail detail;
  final Set<int> watched;
  final int? lastWatched;
  final ValueChanged<int> onPlay;
  final VoidCallback onEpisodes;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final episodes = detail.episodeList;
    if (detail.isMovie || episodes.isEmpty) return const SizedBox.shrink();
    final last = lastWatched == null ? -1 : episodes.indexWhere((e) => e.episodeNumber == lastWatched);
    final count = watched.length.clamp(0, episodes.length);
    final start = (last - 1).clamp(0, episodes.length > 8 ? episodes.length - 8 : 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(loc.langEpisodes, style: palette.typography.subtitle)),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: palette.text, minimumSize: const Size(48, 48)),
          onPressed: onEpisodes,
          icon: const Icon(Icons.playlist_play_rounded),
          label: Text(loc.showMore),
        ),
      ]),
      Wrap(spacing: 12, runSpacing: 4, children: [
        Text(loc.homeEpisodeOf(count, episodes.length), style: palette.typography.caption),
        if (last >= 0) Text('${loc.adLastWatched}: $lastWatched', style: palette.typography.caption),
      ]),
      const SizedBox(height: 8),
      FluentProgressBar(value: count / episodes.length),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = start; i < episodes.length && i < start + 8; i++)
          EpisodeButton(
            number: episodes[i].episodeNumber,
            watched: watched.contains(episodes[i].episodeNumber),
            selected: i == last,
            onPressed: () => onPlay(i),
          ),
      ]),
    ]);
  }
}
