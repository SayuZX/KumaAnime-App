import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/browse/discovery.dart';
import 'package:kumaanime/features/content/browse/discovery_labels.dart';
import 'package:kumaanime/features/content/browse/discovery_sections.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

class _Catalog extends ContentRepository {
  final requests = <({String kind, String sort, ContentData filters})>[];

  @override
  Future<ContentPage> search({
    String query = '',
    String kind = 'all',
    String sort = 'popular',
    int page = 1,
    ContentData filters = const {},
    Future<void>? abortTrigger,
    bool refresh = false,
  }) async {
    requests.add((kind: kind, sort: sort, filters: filters));
    final drama = kind == 'series';
    if (kind == 'indonesian') kind = 'comic';
    return ContentPage(
      items: [
        ContentItem.fromMap({
          'kind': kind,
          'id': 'library:1',
          'playable': true,
          'status': 'completed',
          'title': drama ? 'Red Heroine' : 'Hokusai Manga',
          if (drama) 'collections': ['asian-drama'],
        }),
        if (filters['playable'] != true)
          ContentItem.fromMap({
            'kind': kind,
            'id': 'index:1',
            'playable': false,
            'title': drama ? 'The Long Night' : 'One Piece',
          }),
      ],
      more: false,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  setUpAll(() async {
    await SeasonalCalendar.load();
  });
  for (final (size, language, scale) in const [
    (Size(375, 812), 'id', 1.0),
    (Size(812, 375), 'en', 1.6),
  ]) {
    testWidgets('regional discovery, grants and scope changes at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final before = currentUserSettings;
      final oldTheme = appTheme;
      addTearDown(() {
        currentUserSettings = before;
        appTheme = oldTheme;
      });
      currentUserSettings = SettingsModal(reduceMotion: true, cardScale: 1);
      appTheme = language == 'id' ? AppColors.dark : AppColors.light;
      final locale = Locale(language);
      final l = lookupAppLocalizations(locale);
      final api = _Catalog();
      addTearDown(api.close);
      Future<void> open(Widget page) async {
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: locale,
            theme: AppTheme.build(appTheme),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(scale),
              ),
              child: NovaEventScope(
                now: () => DateTime.utc(2027, 1, 1),
                child: child!,
              ),
            ),
            home: page,
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Finder section(String label) => find.descendant(
        of: find.byType(DiscoverySections),
        matching: find.text(label),
      );
      await open(NovaContentPage(kind: 'movie', repository: api));
      expect(find.byType(NovaDayBadge), findsOneWidget);
      await open(NovaContentPage.drama(repository: api));
      expect(find.text(l.watchHere), findsOneWidget);
      final badge = tester.getRect(find.byType(NovaDayBadge));
      expect(badge.overlaps(tester.getRect(find.text('Red Heroine'))), isFalse);
      expect(badge.overlaps(tester.getRect(find.text(l.watchHere))), isFalse);
      await captureNova(tester, 'drama-$language');
      for (final code in [
        'KR',
        'CN',
        'JP',
        'TH',
        'TW',
        'ID',
        'variety-show',
        'short-drama',
      ]) {
        await tap(section(l.dramaCategory(code)));
        expect(api.requests.last.kind, 'series');
        expect(
          api.requests.last.filters,
          code.length == 2
              ? {'collection': 'asian-drama', 'country': code}
              : {'collection': code},
        );
      }
      await tap(section(l.sortTrending));
      expect(api.requests.last.sort, 'trending');
      expect(find.byType(SeasonalBannerDecoration), findsNothing);
      await tap(section(l.cbLatest));
      expect(api.requests.last.sort, 'latest');
      for (final sort in ['ongoing', 'upcoming', 'completed', 'schedule']) {
        await tap(section(l.dramaCategory(sort)));
        expect(api.requests.last.sort, sort);
      }
      await open(NovaContentPage.comics(repository: api));
      expect(find.byType(NovaDayBadge), findsOneWidget);
      expect(api.requests.last.kind, 'manga');
      expect(api.requests.last.filters, isEmpty);
      await captureNova(tester, 'comics-$language');
      for (final kind in ['manhwa', 'manhua', 'manga']) {
        await tap(section(l.comicCategory(kind)));
        expect(api.requests.last.kind, kind);
      }
      for (final (sort, label) in [
        ('trending', l.cbToday),
        ('chapters', l.cbLatestChapters),
        ('weekly', l.cbWeekly),
      ]) {
        await tap(section(label));
        expect(api.requests.last.sort, sort);
      }
      await tap(section(l.indonesianEditions));
      expect(api.requests.last.kind, 'indonesian');
      await tap(section(l.comicCategory('ID')));
      expect(api.requests.last.kind, 'comic');
      expect(api.requests.last.sort, 'popular');
      expect(api.requests.last.filters, {'country': 'ID'});
      await tap(find.byTooltip(l.cbFilters));
      await tap(find.widgetWithText(SwitchListTile, l.readHere));
      await tap(find.text(l.cbApply));
      expect(api.requests.last.filters, {'country': 'ID', 'playable': true});
      expect(find.byType(SeasonalBannerDecoration), findsNothing);
      expect(find.text('One Piece'), findsNothing);
      await tap(section(l.comicCategory('manhwa')));
      expect(api.requests.last.filters, {'playable': true});
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
