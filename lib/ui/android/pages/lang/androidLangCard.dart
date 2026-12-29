import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/ui/ui.dart';

class AndroidLangCard extends StatelessWidget {
  final SubIndoAnime anime;
  final VoidCallback? onTap;

  const AndroidLangCard({super.key, required this.anime, this.onTap});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final episodes = anime.episodes?.trim() ?? '';
    final meta = <String>[
      if (episodes.isNotEmpty) loc.sidEpisodesCount(episodes),
      if (anime.releaseDay?.trim().isNotEmpty == true) anime.releaseDay!.trim(),
    ];
    return AppContentCard(
      title: anime.title,
      artwork: LayoutBuilder(builder: (context, box) => FluentPoster(
          url: anime.poster, width: box.maxWidth, radius: 0,
        )),
      rating: anime.score?.trim(),
      badge: anime.status?.trim(),
      metadata: meta.isNotEmpty ? meta.join(' · ') : anime.genres.take(2).map((g) => g.title).join(' · '),
      onTap: onTap,
    );
  }
}
