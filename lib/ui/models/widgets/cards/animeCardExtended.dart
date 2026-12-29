import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';

class AnimeCardExtended extends StatelessWidget {
  final int id;
  final String title;
  final String imageUrl;
  final double rating;
  final bool shouldNavigate;
  final bool isAnime;
  final void Function()? afterNavigation;
  final int? watchedEpisodeCount;
  final int? totalEpisodes;
  final String? bannerImageUrl;
  final Color? surfaceColor;
  final double? customWidth;

  const AnimeCardExtended({
    super.key,
    required this.id,
    required this.title,
    required this.imageUrl,
    required this.rating,
    this.shouldNavigate = true,
    this.isAnime = true,
    this.afterNavigation,
    this.watchedEpisodeCount,
    this.totalEpisodes,
    this.bannerImageUrl,
    this.customWidth,
    this.surfaceColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final surface = surfaceColor ?? palette.layer;
    final progress = watchedEpisodeCount != null && (totalEpisodes ?? 0) > 0
        ? (watchedEpisodeCount! / totalEpisodes!).clamp(0.0, 1.0)
        : null;
    void open() {
      if (!isAnime) return AppNotification.warning(loc.animeCardExtMangaNotSupported);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => Info(id: id)))
          .then((_) => afterNavigation?.call());
    }
    return SizedBox(
      width: customWidth ?? 305,
      height: 150,
      child: AppCard(
        color: surface,
        border: false,
        onTap: shouldNavigate || !isAnime ? open : null,
        child: LayoutBuilder(builder: (context, box) {
          final width = (box.maxWidth * .32).clamp(60.0, 104.0);
          return Stack(fit: StackFit.expand, children: [
            if (bannerImageUrl?.isNotEmpty == true) ...[
              FluentPoster(url: bannerImageUrl, width: box.maxWidth, radius: 0),
              DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                colors: [Colors.transparent, palette.layer],
                stops: const [0, .25],
              ))),
            ],
            Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FluentPoster(url: imageUrl, width: width, radius: 0),
              Expanded(child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: palette.typography.subtitle)),
                  if (rating > 0 || totalEpisodes != null || watchedEpisodeCount != null)
                    Row(children: [
                      if (rating > 0) ...[
                        Icon(Icons.star_rounded, size: 16, color: palette.accent),
                        const SizedBox(width: 4),
                        Text(rating.toStringAsFixed(1), style: palette.typography.caption),
                        const SizedBox(width: 8),
                      ],
                      if (totalEpisodes != null || watchedEpisodeCount != null)
                        Expanded(child: Text(
                          watchedEpisodeCount == null
                              ? loc.sidEpisodesCount('$totalEpisodes')
                              : totalEpisodes == null
                                  ? '${loc.episode} $watchedEpisodeCount'
                                  : loc.homeEpisodeOf(watchedEpisodeCount!, totalEpisodes!),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: palette.typography.caption,
                        )),
                    ]),
                  if (progress != null) ...[
                    const SizedBox(height: 8),
                    FluentProgressBar(value: progress),
                  ],
                ]),
              )),
            ]),
          ]);
        }),
      ),
    );
  }
}
