import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmCard.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmPoster.dart';

String filmMetaLine(Lk21Film film) => <String>[
  if (film.year != null && film.year! > 0) '${film.year}',
  if ((film.quality?.trim().isNotEmpty ?? false))
    film.quality!.trim().toUpperCase(),
  if ((film.duration?.trim().isNotEmpty ?? false)) film.duration!.trim(),
].join(' · ');

class FilmSectionHeader extends StatelessWidget {
  final String title;
  final String? trailing;
  final VoidCallback? onTrailingTap;

  const FilmSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.onTrailingTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppSectionHeading(
      title: title,
      gutter: NovaResponsive.screenPadding(context),
      actionLabel: trailing,
      onAction: onTrailingTap,
    );
  }
}

class FilmRatingPill extends StatelessWidget {
  final double rating;
  final bool compact;

  const FilmRatingPill({super.key, required this.rating, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final text = rating.toStringAsFixed(1);
    return AppSurface(
      border: false,
      radius: AppRadius.sm,
      color: Color.alphaBlend(palette.warningSoft, palette.layer),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 3 : 4,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(
            AppIcons.star,
            size: compact ? AppIconSize.xs : AppIconSize.sm,
            color: palette.warning,
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              text,
              semanticsLabel: '${AppLocalizations.of(context).imRating}: $text',
              style: palette.typography.caption.copyWith(
                color: palette.text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FilmHero extends StatelessWidget {
  final List<Lk21Film> films;
  final PageController controller;
  final int page;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<Lk21Film> onOpen;

  const FilmHero({
    super.key,
    required this.films,
    required this.controller,
    required this.page,
    required this.onPageChanged,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    if (films.isEmpty) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    return CatalogCarousel(
      decoration: const SeasonalBannerDecoration(),
      controller: controller,
      page: page,
      count: films.length,
      interval: const Duration(seconds: 5),
      onPageChanged: onPageChanged,
      builder: (context, i) {
        final film = films[i];
        final meta = filmMetaLine(film);
        return CatalogSpotlight(
          posterOnly: true,
          title: film.title,
          eyebrow: meta.isEmpty ? loc.filmTitle : meta,
          details: film.genres.take(3).toList(),
          rating: (film.rating ?? 0) > 0
              ? film.rating!.toStringAsFixed(1)
              : null,
          action: loc.adInfoTable,
          onOpen: () => onOpen(film),
          artwork: FilmPoster(film: film, radius: 0),
        );
      },
    );
  }
}

class FilmRankRail extends StatelessWidget {
  final List<Lk21Film> films;
  final ValueChanged<Lk21Film> onOpen;

  const FilmRankRail({super.key, required this.films, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    if (films.isEmpty) return const SizedBox.shrink();
    final width =
        (MediaQuery.sizeOf(context).width >= 600 ? 138 : 108) * catalogScale;
    return SizedBox(
      height: width * 1.5,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        ),
        itemCount: films.length.clamp(0, 10),
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.md),
        itemBuilder: (context, i) {
          final film = films[i];
          return SizedBox(
            width: width,
            child: AppAnimatedCard(
              semanticsLabel: '${i + 1}. ${film.title}',
              border: false,
              onTap: () => onOpen(film),
              child: ExcludeSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FilmPoster(film: film, radius: 0, showTitle: true),
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: i < 3 ? palette.accent : palette.layer,
                          borderRadius: const BorderRadiusDirectional.only(
                            bottomEnd: Radius.circular(AppRadius.md),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.xs,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: palette.typography.subtitle.copyWith(
                              fontWeight: FontWeight.w800,
                              color: i < 3 ? palette.onAccent : palette.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class FilmListRow extends StatelessWidget {
  final Lk21Film film;
  final int? rank;
  final VoidCallback onTap;

  const FilmListRow({
    super.key,
    required this.film,
    required this.onTap,
    this.rank,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final meta = filmMetaLine(film);
    final genres = film.genres.take(2).join(' · ');
    final screenWidth = MediaQuery.sizeOf(context).width;
    final gutter = screenWidth > 864
        ? (screenWidth - 800) / 2
        : AppSpacing.gutter(screenWidth);
    return AppAnimatedCard(
      onTap: onTap,
      margin: EdgeInsets.fromLTRB(gutter, 0, gutter, AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.sm),
      border: false,
      shadowLevel: 1,
      child: Row(
        children: [
          SizedBox(
            width: 64,
            height: 96,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  child: FilmPoster(film: film, radius: AppRadius.md),
                ),
                if (rank != null)
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: AppSurface(
                      border: false,
                      radius: AppRadius.sm,
                      color: rank! < 3 ? palette.accent : palette.layer,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xs,
                      ),
                      child: Text(
                        '${rank! + 1}',
                        style: palette.typography.caption.copyWith(
                          fontWeight: FontWeight.w800,
                          color: rank! < 3 ? palette.onAccent : palette.text,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  film.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong,
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: palette.typography.caption,
                  ),
                ],
                if (genres.isNotEmpty || (film.rating ?? 0) > 0) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if ((film.rating ?? 0) > 0)
                        FilmRatingPill(rating: film.rating!, compact: true),
                      if (genres.isNotEmpty)
                        Text(
                          genres,
                          style: palette.typography.caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
    );
  }
}

class FilmPosterRail extends StatelessWidget {
  final List<Lk21Film> films;
  final ValueChanged<Lk21Film> onOpen;

  const FilmPosterRail({super.key, required this.films, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    if (films.isEmpty) return const SizedBox.shrink();
    final width =
        (MediaQuery.sizeOf(context).width >= 600 ? 144 : 112) * catalogScale;
    return SizedBox(
      height: width * 1.5 + posterCaptionHeight(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        ),
        itemCount: films.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) => SizedBox(
          width: width,
          child: AndroidFilmCard(film: films[i], onTap: () => onOpen(films[i])),
        ),
      ),
    );
  }
}

class FilmFilterBar extends StatelessWidget {
  final String label;
  final Object icon;
  final VoidCallback onClear;

  const FilmFilterBar({
    super.key,
    required this.label,
    required this.icon,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return AppSurface(
      border: false,
      margin: EdgeInsets.symmetric(horizontal: gutter),
      padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
      child: Row(
        children: [
          AppIcon(icon, size: AppIconSize.md, color: palette.text),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: palette.typography.bodyStrong,
            ),
          ),
          AppIconButton(
            tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
            onPressed: onClear,
            icon: NovaIcons.close,
          ),
        ],
      ),
    );
  }
}
