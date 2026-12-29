import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';

class FilmPoster extends StatelessWidget {
  final Lk21Film film;
  final double radius;
  final BoxFit fit;
  final bool showTitle;

  const FilmPoster({
    super.key,
    required this.film,
    this.radius = AppRadius.md,
    this.fit = BoxFit.cover,
    this.showTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    if (film.poster.trim().isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: FilmPosterFallback(
          title: film.title,
          kind: film.quality,
          isSeries: film.isSeries,
          showTitle: showTitle,
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) => FluentPoster(
        url: film.poster,
        width: box.hasBoundedWidth ? box.maxWidth : null,
        radius: radius,
        fit: fit,
        alignment: const Alignment(0, -.48),
      ),
    );
  }
}

class FilmPosterFallback extends StatelessWidget {
  final String title;
  final String? kind;
  final bool isSeries;
  final bool showTitle;

  const FilmPosterFallback({
    super.key,
    required this.title,
    this.kind,
    this.isSeries = false,
    this.showTitle = false,
  });

  String get _initials {
    final words = title
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final w = words.first;
      return w.characters.take(2).toString().toUpperCase();
    }
    return '${words[0].characters.first}${words[1].characters.first}'
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return ColoredBox(
      color: palette.layerAlt,
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = box.maxHeight < 120;
          final unit =
              box.biggest.shortestSide.isFinite && box.biggest.shortestSide > 0
              ? box.biggest.shortestSide
              : 120.0;
          final glyph = (unit * 0.34).clamp(14.0, 72.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              PositionedDirectional(
                end: AppSpacing.sm,
                bottom: AppSpacing.sm,
                child: AppIcon(
                  isSeries ? AppIcons.tv01 : AppIcons.film01,
                  size: AppIconSize.md,
                  color: palette.textSub,
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.sm,
                  compact ? 28 : 32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (!showTitle &&
                        !compact &&
                        kind?.trim().isNotEmpty == true)
                      Text(
                        kind!.trim().toUpperCase(),
                        style: palette.typography.caption.copyWith(
                          color: palette.text,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      const SizedBox.shrink(),
                    if (!compact)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _initials,
                            style: TextStyle(
                              color: palette.text.withValues(alpha: 0.5),
                              fontSize: glyph,
                              fontWeight: FontWeight.w900,
                              height: 1,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
                      ),
                    if (showTitle)
                      Flexible(
                        child: Text(
                          title,
                          maxLines: compact ? 2 : 3,
                          overflow: TextOverflow.ellipsis,
                          style: palette.typography.caption.copyWith(
                            color: palette.text,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
