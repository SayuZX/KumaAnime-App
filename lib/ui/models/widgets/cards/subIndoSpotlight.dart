import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:material_ui/material_ui.dart';

class SubIndoSpotlight extends StatefulWidget {
  const SubIndoSpotlight({
    super.key,
    required this.items,
    required this.count,
    required this.eyebrow,
    required this.onOpen,
  });

  final List<SubIndoAnime> items;
  final int count;
  final String eyebrow;
  final ValueChanged<SubIndoAnime> onOpen;

  @override
  State<SubIndoSpotlight> createState() => _SubIndoSpotlightState();
}

class _SubIndoSpotlightState extends State<SubIndoSpotlight> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return CatalogCarousel(
      decoration: const SeasonalBannerDecoration(),
      controller: _controller,
      page: _page.clamp(0, widget.count - 1),
      count: widget.count,
      interval: const Duration(seconds: 6),
      onPageChanged: (i) => setState(() => _page = i),
      builder: (context, i) {
        final anime = widget.items[i];
        return CatalogSpotlight(
          posterOnly: true,
          title: anime.title,
          eyebrow: widget.eyebrow,
          action: loc.homeWatch,
          onOpen: () => widget.onOpen(anime),
          artwork: LayoutBuilder(
            builder: (context, box) => FluentPoster(
              url: anime.poster,
              width: box.maxWidth,
              radius: 0,
              alignment: const Alignment(0, -.55),
            ),
          ),
          rating: anime.score?.trim(),
          details: [
            if (anime.episodes?.isNotEmpty == true)
              loc.sidEpisodesCount(anime.episodes!),
            if (anime.releaseDay?.isNotEmpty == true) anime.releaseDay!,
            if (anime.genres.isNotEmpty) anime.genres.first.title,
          ],
        );
      },
    );
  }
}
