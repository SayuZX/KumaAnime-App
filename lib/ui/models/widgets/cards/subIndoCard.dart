import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';

class SubIndoCard extends StatelessWidget {
  final SubIndoAnime anime;
  final void Function() onTap;
  final String? badge;
  final bool isSubIndo;

  const SubIndoCard({
    super.key,
    required this.anime,
    required this.onTap,
    this.badge,
    this.isSubIndo = true,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final meta = [
      isSubIndo ? loc.subIndo : loc.subEng,
      if (anime.episodes?.isNotEmpty == true) loc.sidEpisodesCount(anime.episodes!),
    ];
    return AppContentCard(
      title: anime.title,
      artwork: LayoutBuilder(builder: (context, box) => FluentPoster(
          url: anime.poster, width: box.maxWidth, radius: 0,
        )),
      badge: badge ?? anime.status ?? anime.releaseDay,
      metadata: meta.join(' · '),
      rating: anime.score?.trim(),
      onTap: onTap,
    );
  }
}
