import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmPoster.dart'
    show FilmPosterFallback;
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import 'detail_loader.dart';
import 'discovery_labels.dart';
import 'presentation.dart';

class NovaContentCard extends StatelessWidget {
  const NovaContentCard({
    super.key,
    required this.item,
    required this.onTap,
    this.heroTag,
  });
  final ContentItem item;
  final VoidCallback onTap;
  final Object? heroTag;

  String badge(AppLocalizations l) => l.publication(item.status);
  Object get icon => AppIcons.film01;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AppContentCard(
      title: item.title,
      metadata: [
        if (item.text('providerName').isNotEmpty) item.text('providerName'),
        l.label(item),
      ].join(' · '),
      metaIcon: icon,
      rating: item.rating > 0 ? l.score(item.rating) : null,
      badge: item.silentEdition ? l.silentFilm : switch (item.text('relation').toLowerCase()) {
        'prequel' => l.cbPrequel,
        'sequel' => l.cbSequel,
        _ => badge(l),
      },
      onTap: onTap,
      artwork: _Cover(item, heroTag: heroTag),
    );
  }
}

class NovaMovieCard extends NovaContentCard {
  const NovaMovieCard({
    super.key,
    required super.item,
    required super.onTap,
    super.heroTag,
  });
  @override
  String badge(AppLocalizations l) =>
      item.kind == ContentKind.movie && item.duration > 0
      ? l.cbMinutes(item.duration)
      : item.episodeCount > 0
      ? l.cbEpisodeCount(item.episodeCount)
      : super.badge(l);
}

class NovaAnimeCard extends NovaContentCard {
  const NovaAnimeCard({
    super.key,
    required super.item,
    required super.onTap,
    super.heroTag,
  });
  @override
  Object get icon => AppIcons.tv01;
  @override
  String badge(AppLocalizations l) =>
      item.subtitleLanguages.any((s) => s == 'id' || s == 'ind')
      ? l.cbSub
      : super.badge(l);
}

class NovaMangaCard extends NovaContentCard {
  const NovaMangaCard({
    super.key,
    required super.item,
    required super.onTap,
    super.heroTag,
  });
  @override
  Object get icon => AppIcons.bookmark01;
  @override
  String badge(AppLocalizations l) => item.text('latestChapter').isNotEmpty
      ? l.cbExtraChapter(item.text('latestChapter'))
      : item.chapterCount > 0
      ? l.cbChapterCount(item.chapterCount)
      : super.badge(l);
}

Widget catalogCard(ContentItem item, Object tag, VoidCallback onTap) =>
    switch (item.kind) {
      ContentKind.anime || ContentKind.donghua => NovaAnimeCard(
        item: item,
        onTap: onTap,
        heroTag: tag,
      ),
      ContentKind.movie || ContentKind.series => NovaMovieCard(
        item: item,
        onTap: onTap,
        heroTag: tag,
      ),
      _ => NovaMangaCard(item: item, onTap: onTap, heroTag: tag),
    };

class _Cover extends StatelessWidget {
  const _Cover(this.item, {this.heroTag});
  final ContentItem item;
  final Object? heroTag;
  @override
  Widget build(BuildContext context) {
    final image = item.poster.isNotEmpty
        ? FluentPoster(url: item.poster, radius: AppRadius.md)
        : ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: item.readable
                ? ColoredBox(
                    color: context.appColors.accentSoft,
                    child: Center(
                      child: AppIcon(
                        AppIcons.bookmark01,
                        color: context.appColors.accent,
                        size: AppIconSize.lg,
                      ),
                    ),
                  )
                : FilmPosterFallback(
                    title: item.title,
                    kind: AppLocalizations.of(context).category(item.kind.name),
                    isSeries: item.kind == ContentKind.series,
                  ),
          );
    if (AppAnimations.disabled(context)) return image;
    return Hero(tag: heroTag ?? ('catalog', item.id), child: image);
  }
}

class NovaProgressCard extends StatelessWidget {
  const NovaProgressCard({
    super.key,
    required this.item,
    required this.onTap,
    required this.heroTag,
    required this.subtitle,
    this.progress,
  });
  final ContentItem item;
  final Object heroTag;
  final VoidCallback onTap;
  final String subtitle;
  final double? progress;

  @override
  Widget build(BuildContext context) => NovaCard(
    variant: NovaCardVariant.media,
    onTap: onTap,
    padding: const EdgeInsets.all(AppSpacing.sm),
    child: Row(
      children: [
        SizedBox(width: 60, height: 90, child: _Cover(item, heroTag: heroTag)),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.appColors.typography.bodyStrong,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.appColors.typography.caption,
              ),
              if (progress != null) ...[
                const SizedBox(height: AppSpacing.sm),
                LinearProgressIndicator(value: progress),
              ],
            ],
          ),
        ),
        AppIcon(
          item.readable ? AppIcons.bookmark01 : AppIcons.playCircle,
          color: context.appColors.accent,
        ),
      ],
    ),
  );
}

class NovaContentBanner extends StatelessWidget {
  const NovaContentBanner({super.key, required this.item, this.heroTag});
  final ContentItem item;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    return AppSwap(
      child: _BannerContent(
        key: ValueKey(item.id),
        item: item,
        heroTag: heroTag,
      ),
    );
  }
}

class _BannerContent extends StatelessWidget {
  const _BannerContent({required super.key, required this.item, this.heroTag});
  final ContentItem item;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, box) {
        final drama = item.isDrama;
        final collections = drama ? item.data['collections'] as List : const [];
        final compact = drama && MediaQuery.sizeOf(context).height < 500;
        final width = (box.maxWidth * .28).clamp(70.0, compact ? 96.0 : 146.0);
        final backHeight = compact
            ? (MediaQuery.sizeOf(context).height * .33)
                  .clamp(84.0, 156.0)
                  .roundToDouble()
            : (box.maxWidth * (drama ? .56 : .46))
                  .clamp(120.0, 300.0)
                  .roundToDouble();
        final hasBanner = item.banner.isNotEmpty || item.poster.isNotEmpty;
        final showCover = !drama || item.poster.isNotEmpty;
        final overlap = hasBanner && showCover ? width * .5 : 0.0;
        return Stack(
          children: [
            if (hasBanner)
              SizedBox(
                height: backHeight,
                width: box.maxWidth,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FluentPoster(
                      url: item.banner.isEmpty ? item.poster : item.banner,
                      radius: 0,
                      alignment: Alignment.topCenter,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            colors.background.withValues(alpha: 0),
                            colors.background,
                          ],
                          stops: drama
                              ? [colors.isDark ? .28 : .16, .98]
                              : const [.3, 1],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                hasBanner ? backHeight - overlap : AppSpacing.md,
                AppSpacing.lg,
                0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showCover) ...[
                    SizedBox(
                      width: width,
                      height: width * 1.5,
                      child: _Cover(item, heroTag: heroTag),
                    ),
                    const SizedBox(width: AppSpacing.md),
                  ],
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: overlap),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              item.title,
                              style: colors.typography.title,
                            ),
                          ),
                          if (item.originalTitle.isNotEmpty &&
                              item.originalTitle != item.title)
                            Text(
                              item.originalTitle,
                              style: colors.typography.bodySub,
                            ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            drama
                                ? [
                                    if (item.year > 0) item.year,
                                    if (item.country.isNotEmpty) item.country,
                                    if (collections.contains('short-drama'))
                                      l.dramaCategory('short-drama')
                                    else if (collections.contains('variety-show'))
                                      l.dramaCategory('variety-show')
                                    else
                                      l.cbSeries,
                                  ].join(' · ')
                                : l.label(item),
                            style: colors.typography.bodySub,
                          ),
                          if (item.rating > 0)
                            Row(
                              children: [
                                AppIcon(
                                  AppIcons.star,
                                  color: colors.accent,
                                  size: AppIconSize.sm,
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Text(
                                  l.score(item.rating),
                                  style: colors.typography.bodyStrong,
                                  semanticsLabel: l.cbRating(
                                    l.score(item.rating),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class NovaMetadataSection extends StatelessWidget {
  const NovaMetadataSection({
    super.key,
    required this.label,
    required this.values,
    this.onSelect,
  });
  final String label;
  final List<String> values;
  final ValueChanged<String>? onSelect;
  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.appColors.typography.caption),
          if (onSelect == null)
            Text(values.join(' · '), style: context.appColors.typography.body)
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final value in values)
                    TextButton(
                      onPressed: () => onSelect!(value),
                      child: Text(value),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class NovaContentError extends StatelessWidget {
  const NovaContentError({
    super.key,
    required this.message,
    this.onRetry,
    this.action,
  });
  final String message;
  final VoidCallback? onRetry;
  final String? action;
  @override
  Widget build(BuildContext context) => NovaCard(
    padding: AppSpacing.cardInsets,
    child: Row(
      children: [
        AppIcon(AppIcons.alertCircle, color: context.appColors.textSub),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(message, style: context.appColors.typography.body),
          ),
        ),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            child: Text(action ?? AppLocalizations.of(context).cbRetry),
          ),
      ],
    ),
  );
}

class ReleaseClock extends StatefulWidget {
  const ReleaseClock({
    super.key,
    required this.release,
    this.dateOnly = false,
    this.label,
    this.onRelease,
  });
  final DateTime release;
  final bool dateOnly;
  final String? label;
  final VoidCallback? onRelease;
  @override
  State<ReleaseClock> createState() => _ReleaseClockState();
}

class _ReleaseClockState extends State<ReleaseClock> {
  Timer? _timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(ReleaseClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.release != widget.release) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    final left = widget.release.difference(DateTime.now());
    if (!TickerMode.valuesOf(context).enabled ||
        left <= Duration.zero ||
        widget.dateOnly)
      return;
    final step = left.inMinutes > 0
        ? const Duration(minutes: 1)
        : const Duration(seconds: 1);
    _timer = Timer(
      Duration(milliseconds: left.inMilliseconds % step.inMilliseconds + 1),
      () {
        if (!mounted) return;
        setState(_schedule);
        if (!widget.release.isAfter(DateTime.now())) widget.onRelease?.call();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final left = widget.release.difference(DateTime.now());
    return Text(
      [
        ?widget.label,
        widget.dateOnly
            ? MaterialLocalizations.of(context).formatMediumDate(widget.release)
            : l.dateTime(widget.release),
        if (!widget.dateOnly && left > Duration.zero)
          left.inMinutes > 0
              ? l.cbCountdown(left.inHours, left.inMinutes % 60)
              : l.cbSeconds(left.inSeconds + 1),
      ].join(' · '),
      style: context.appColors.typography.caption,
    );
  }
}
