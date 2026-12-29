import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmPoster.dart';

class AndroidFilmCard extends StatelessWidget {
  final Lk21Film film;
  final VoidCallback? onTap;

  const AndroidFilmCard({super.key, required this.film, this.onTap});

  @override
  Widget build(BuildContext context) {
    final rating = film.rating;
    final meta = <String>[
      if (film.year != null && film.year! > 0) '${film.year}',
      if (film.duration?.trim().isNotEmpty ?? false) film.duration!.trim(),
    ];
    return AppContentCard(
      title: film.title,
      artwork: FilmPoster(film: film, radius: 0),
      rating: rating != null && rating > 0 ? rating.toStringAsFixed(1) : null,
      badge: film.quality?.trim(),
      metadata: meta.isNotEmpty ? meta.join(' • ') : film.genres.take(2).join(' · '),
      onTap: onTap,
    );
  }
}
