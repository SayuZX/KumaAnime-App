import 'package:intl/intl.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart'
    show safeMediaUri;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../content.dart';

extension BrowseStrings on AppLocalizations {
  String category(String value) => switch (value) {
    'movie' => cbMovies,
    'series' => cbSeries,
    'anime' => cbAnime,
    'donghua' => cbDonghua,
    'manga' => cbManga,
    'manhwa' => cbManhwa,
    'manhua' => cbManhua,
    'comic' => cbComics,
    'novel' => cbNovels,
    'actor' => cbActors,
    'character' => cbCharacters,
    'studio' => cbStudios,
    'author' => cbAuthors,
    'artist' => cbArtists,
    'country' => cbCountry,
    'genre' => cbGenres,
    'language' => cbLanguage,
    'format' => cbFormat,
    'season' => cbSeason,
    'year' => cbYear,
    'status' => cbStatus,
    'sub' => cbSub,
    'collection' => cbCollections,
    _ => cbAll,
  };

  String ordering(String value, {bool reading = false}) => switch (value) {
    'trending' => cbToday,
    'weekly' => cbWeekly,
    'latest' => reading ? cbLatestRelease : cbLatest,
    'chapters' => cbLatestChapters,
    'updated' => cbUpdated,
    'added' => cbAdded,
    'top' => cbTop,
    'upcoming' => cbUpcoming,
    'playing' => cbPlaying,
    'ongoing' => cbOngoing,
    'completed' => cbCompleted,
    'seasonal' => cbSeasonal,
    'schedule' => cbSchedule,
    'recommended' => cbRecommended,
    'name' => cbAlphabetical,
    _ => cbPopular,
  };

  String publication(String value) => switch (value.toLowerCase()) {
    'ongoing' || 'running' || 'airing' || 'publishing' => cbOngoing,
    'completed' || 'finished' || 'ended' => cbCompleted,
    'hiatus' => cbHiatus,
    'upcoming' || 'planned' || 'not_yet_released' => cbUpcoming,
    _ => value,
  };

  String label(ContentItem item) => [
    category(item.kind.name),
    if (item.year > 0) item.year,
    if (item.country.isNotEmpty) item.country,
  ].join(' · ');

  String unitTitle(ContentUnit unit, bool reading) => unit.number > 0
      ? (reading ? cbChapter(unit.number) : cbEpisode(unit.number))
      : (unit.title.isNotEmpty
            ? unit.title
            : (reading ? cbChapters : cbEpisodes));

  String dateTime(DateTime date) =>
      DateFormat.yMMMd(localeName).add_jm().format(date.toLocal());
  String score(double rating) => NumberFormat('0.#', localeName).format(rating);
}

Future<void> openSource(BuildContext context, String raw) async {
  final loc = AppLocalizations.of(context);
  final uri = safeMediaUri(raw);
  if (uri != null) {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // A platform can refuse the URL even when a browser is installed.
    }
  }
  AppNotification.error(loc.cbLinkError);
}

Future<void> openBrowsePage(BuildContext context, Widget child) =>
    Navigator.of(context).push<void>(
      AppAnimations.disabled(context)
          ? PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (_, _, _) => child,
            )
          : MaterialPageRoute<void>(builder: (_) => child),
    );

class BrowseHeading extends StatelessWidget {
  const BrowseHeading(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: context.appColors.typography.subtitle),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class BrowseStrip extends StatelessWidget {
  const BrowseStrip({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(spacing: AppSpacing.sm, children: children),
  );
}
