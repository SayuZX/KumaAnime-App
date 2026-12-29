import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmCard.dart';
import 'package:kumaanime/core/ui/ui.dart';

Widget _host(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

Lk21Film _film({
  String title = 'Ne Zha 2',
  String? quality = 'HD',
  double? rating = 8.1,
  int? year = 2025,
  String? duration = '02:24',
  String poster = 'https://poster.assetsy.de/x.jpg',
}) {
  return Lk21Film(
    filmId: 'ne-zha-2-2025',
    title: title,
    poster: poster,
    quality: quality,
    rating: rating,
    year: year,
    duration: duration,
  );
}

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  group('AndroidFilmCard', () {
    testWidgets('renders title, rating, quality and meta', (tester) async {
      await tester.pumpWidget(_host(
        SizedBox(width: 132, height: 132 * 1.5 + 84, child: AndroidFilmCard(film: _film())),
      ));
      await tester.pump();

      expect(find.text('Ne Zha 2'), findsOneWidget);
      expect(find.text('8.1'), findsOneWidget);
      expect(find.text('HD'), findsOneWidget);
      expect(find.text('2025 • 02:24'), findsOneWidget);
    });

    testWidgets('omits optional fields when missing without overflow', (tester) async {
      await tester.pumpWidget(_host(
        SizedBox(
          width: 132,
          height: 132 * 1.5 + 84,
          child: AndroidFilmCard(
            film: _film(quality: null, rating: null, year: null, duration: null),
          ),
        ),
      ));
      await tester.pump();

      expect(find.text('Ne Zha 2'), findsOneWidget);
      expect(find.text('HD'), findsNothing);
      expect(find.text('8.1'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('does not overflow with a long title in a real grid cell', (tester) async {
      final w = 132 * androidCardScale;
      await tester.pumpWidget(_host(
        GridView(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: w,
            mainAxisExtent: w * 1.5 + 84,
            crossAxisSpacing: 12,
            mainAxisSpacing: 14,
          ),
          children: [
            AndroidFilmCard(
              film: _film(
                title: 'Musical Touken Ranbu Higekiri Hizamaru Duo Performance 2020 SOGA Extended',
              ),
            ),
          ],
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('empty poster url falls back to placeholder, no crash', (tester) async {
      await tester.pumpWidget(_host(
        SizedBox(
          width: 132,
          height: 132 * 1.5 + 84,
          child: AndroidFilmCard(film: _film(poster: '')),
        ),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Ne Zha 2'), findsOneWidget);
    });

    testWidgets('fires onTap', (tester) async {
      var tapped = false;
      await tester.pumpWidget(_host(
        SizedBox(
          width: 132,
          height: 132 * 1.5 + 84,
          child: AndroidFilmCard(film: _film(), onTap: () => tapped = true),
        ),
      ));
      await tester.pump();

      await tester.tap(find.text('Ne Zha 2'));
      await tester.pump();
      expect(tapped, true);
    });

    testWidgets('renders in light theme without exception', (tester) async {
      currentUserSettings = SettingsModal(darkMode: false, cardScale: 1.0);
      appTheme = AppColors.light;

      await tester.pumpWidget(_host(
        SizedBox(width: 132, height: 132 * 1.5 + 84, child: AndroidFilmCard(film: _film())),
      ));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Ne Zha 2'), findsOneWidget);
    });
  });

  group('film localization', () {
    testWidgets('english keys resolve', (tester) async {
      late AppLocalizations loc;
      await tester.pumpWidget(_host(Builder(builder: (context) {
        loc = AppLocalizations.of(context);
        return const SizedBox();
      })));
      await tester.pump();

      expect(loc.filmTitle, 'Movies');
      expect(loc.filmLatest, 'Latest');
      expect(loc.filmPopular, 'Popular');
      expect(loc.filmTopRated, 'Top Rated');
      expect(loc.filmEmpty.isNotEmpty, true);
      expect(loc.filmLoadError.isNotEmpty, true);
      expect(loc.filmVotes(57), contains('57'));
    });

    testWidgets('indonesian keys resolve', (tester) async {
      late AppLocalizations loc;
      await tester.pumpWidget(_host(
        Builder(builder: (context) {
          loc = AppLocalizations.of(context);
          return const SizedBox();
        }),
        locale: const Locale('id'),
      ));
      await tester.pump();

      expect(loc.filmTitle, 'Film');
      expect(loc.filmWatch, 'Tonton');
      expect(loc.filmRelated, 'Film Terkait');
      expect(loc.filmServers, 'Sumber Pemutaran');
      expect(loc.filmVotes(57), contains('57'));
    });
  });
}
