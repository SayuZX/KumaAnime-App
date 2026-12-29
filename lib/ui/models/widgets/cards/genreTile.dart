import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/mainNavProvider.dart';

/// Reuse artwork from the current catalog rather than fetching a second feed.
class GenreTile extends StatelessWidget {
  final String genre;
  final VoidCallback onTap;

  const GenreTile({super.key, required this.genre, required this.onTap});

  IconData get _icon => switch (genre) {
    'Action' => Icons.bolt_rounded,
    'Adventure' => Icons.explore_outlined,
    'Comedy' => Icons.sentiment_very_satisfied_rounded,
    'Drama' => Icons.theater_comedy_outlined,
    'Fantasy' => Icons.auto_awesome_outlined,
    'Horror' => Icons.nights_stay_outlined,
    'Mecha' => Icons.smart_toy_outlined,
    'Music' => Icons.headphones_rounded,
    'Mystery' => Icons.search_rounded,
    'Psychological' => Icons.psychology_outlined,
    'Romance' => Icons.favorite_border_rounded,
    'Sci-Fi' => Icons.rocket_launch_outlined,
    'Slice of Life' => Icons.coffee_outlined,
    'Sports' => Icons.sports_basketball_outlined,
    'Supernatural' => Icons.dark_mode_outlined,
    'Thriller' => Icons.visibility_outlined,
    _ => Icons.local_movies_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final image = context.select<MainNavProvider?, String?>((provider) {
      if (provider == null) return null;
      for (final item in provider.trendingList) {
        if (item.genres.contains(genre)) return item.banner ?? item.cover;
      }
      return null;
    });
    return Material(
      color: palette.layer,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (image != null) ...[
          LayoutBuilder(builder: (context, box) => FluentPoster(
            url: image, width: box.maxWidth, radius: 0,
          )),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Colors.black38, Colors.black87],
          ))),
        ] else
          Align(alignment: AlignmentDirectional.topEnd,
            child: Icon(_icon, size: 80, color: palette.accentSoft)),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Align(alignment: AlignmentDirectional.bottomStart, child: Text(
            genre, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: palette.typography.subtitle.copyWith(
              color: image != null ? Colors.white : palette.text,
              fontWeight: FontWeight.w700,
            ),
          )),
        ),
        Material(type: MaterialType.transparency, child: InkWell(
          onTap: onTap, focusColor: palette.accentBorder,
        )),
      ]),
    );
  }
}

SliverGridDelegateWithMaxCrossAxisExtent genreGrid(BuildContext context) =>
    SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: MediaQuery.sizeOf(context).width >= 600 ? 252 : 204,
      mainAxisExtent: 64 + MediaQuery.textScalerOf(context).scale(17) * 2.5,
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
    );
