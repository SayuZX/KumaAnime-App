import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmPoster.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmSections.dart';
import 'package:kumaanime/core/ui/ui.dart';

Widget _host(Widget child) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

Lk21Film _film({
  String title = 'Sengkolo: Petaka Satu Suro',
  String poster = '',
  double? rating = 5.3,
  int? year = 2026,
  String type = 'movie',
  List<String> genres = const ['Drama', 'Horror'],
}) => Lk21Film(
  filmId: 'sengkolo',
  title: title,
  poster: poster,
  quality: 'Movie',
  rating: rating,
  year: year,
  genres: genres,
  type: type,
  source: 'cyberfort',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await SeasonalCalendar.load();
  });
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  group('FilmPosterFallback', () {
    testWidgets('renders a designed tile instead of a blank box', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const SizedBox(
            width: 140,
            height: 210,
            child: FilmPosterFallback(title: 'Bionic Woman', kind: 'TV Show'),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('TV SHOW'), findsOneWidget);
      expect(find.text('BW'), findsOneWidget);
    });

    testWidgets('hides the title unless asked, so cards do not duplicate it', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          SizedBox(width: 140, height: 210, child: FilmPoster(film: _film())),
        ),
      );
      await tester.pump();
      expect(find.text('Sengkolo: Petaka Satu Suro'), findsNothing);

      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 140,
            height: 210,
            child: FilmPoster(film: _film(), showTitle: true),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Sengkolo: Petaka Satu Suro'), findsOneWidget);
    });

    testWidgets('single word and empty titles do not crash initials', (
      tester,
    ) async {
      for (final t in ['Mayday', '', '   ', 'A']) {
        await tester.pumpWidget(
          _host(
            SizedBox(
              width: 140,
              height: 210,
              child: FilmPosterFallback(title: t),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'title "$t" crashed');
      }
    });
  });

  group('film sections', () {
    testWidgets('hero without a poster opens details from its title', (
      tester,
    ) async {
      Lk21Film? opened;
      await tester.pumpWidget(
        _host(
          NovaEventScope(
            now: () => DateTime.utc(2027, 1, 1),
            child: FilmHero(
              films: [
                _film(),
                _film(title: 'Mayday'),
              ],
              controller: PageController(),
              page: 0,
              onPageChanged: (_) {},
              onOpen: (film) => opened = film,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Sengkolo: Petaka Satu Suro'), findsOneWidget);
      expect(find.textContaining('Drama'), findsOneWidget);
      expect(find.textContaining('Horror'), findsOneWidget);
      final badge = tester.getRect(find.byType(NovaDayBadge));
      expect(badge.overlaps(tester.getRect(find.byType(FilmPoster))), isFalse);
      expect(find.text('5.3'), findsOneWidget);
      expect(badge.overlaps(tester.getRect(find.text('5.3'))), isFalse);
      await tester.tap(find.text('Sengkolo: Petaka Satu Suro'));
      expect(opened?.filmId, 'sengkolo');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('list row shows rank, title and rating', (tester) async {
      await tester.pumpWidget(
        _host(FilmListRow(film: _film(), rank: 0, onTap: () {})),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('5.3'), findsOneWidget);
      expect(find.text('Sengkolo: Petaka Satu Suro'), findsOneWidget);
    });

    testWidgets('rank rail renders ordinal numbers', (tester) async {
      await tester.pumpWidget(
        _host(
          SizedBox(
            height: 150,
            child: FilmRankRail(
              films: [
                _film(),
                _film(title: 'Mayday'),
              ],
              onOpen: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('filter bar exposes a clear action', (tester) async {
      var cleared = false;
      await tester.pumpWidget(
        _host(
          FilmFilterBar(
            label: 'Indonesia',
            icon: Icons.public,
            onClear: () => cleared = true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Indonesia'), findsOneWidget);
      final loc = MaterialLocalizations.of(
        tester.element(find.byType(FilmFilterBar)),
      );
      await tester.tap(find.byTooltip(loc.clearButtonTooltip));
      expect(cleared, true);
    });

    testWidgets('section header renders its title', (tester) async {
      await tester.pumpWidget(
        _host(const FilmSectionHeader(title: 'Highest rated')),
      );
      await tester.pump();
      expect(find.text('Highest rated'), findsOneWidget);
    });
  });

  test('new film localization keys resolve in both locales', () async {
    for (final locale in [const Locale('en'), const Locale('id')]) {
      final loc = await AppLocalizations.delegate.load(locale);
      expect(loc.filmCountries.isNotEmpty, true);
      expect(loc.filmCountryTitle.isNotEmpty, true);
      expect(loc.filmJustAdded.isNotEmpty, true);
      expect(loc.filmHighestRated.isNotEmpty, true);
      expect(loc.filmAllTitles.isNotEmpty, true);
      expect(loc.filmTopTen('Popular').contains('Popular'), true);
    }
  });
}
