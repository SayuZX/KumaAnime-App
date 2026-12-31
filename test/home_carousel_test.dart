import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:kumaanime/ui/models/widgets/cards/subIndoSpotlight.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await SeasonalCalendar.load();
  });
  testWidgets(
    'Compact spotlight supports swipe and separate list actions at large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = PageController();
      addTearDown(controller.dispose);
      int? opened;
      int? added;
      int? changed;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.light),
          locale: const Locale('id'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: const TextScaler.linear(2.5),
            ),
            child: NovaEventScope(
              now: () => DateTime.utc(2027, 1, 1),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: CatalogCarousel(
              decoration: const SeasonalBannerDecoration(),
              controller: controller,
              page: 0,
              count: 2,
              interval: const Duration(seconds: 2),
              onPageChanged: (index) => changed = index,
              builder: (context, index) {
                final loc = AppLocalizations.of(context);
                return CatalogSpotlight(
                  artwork: const ColoredBox(color: Colors.white),
                  title: 'Frieren: Beyond Journey’s End $index',
                  eyebrow: loc.homeTrending,
                  details: const ['Adventure', 'Drama', 'Fantasy'],
                  rating: 'Not yet rated',
                  action: loc.adInfoTable,
                  onOpen: () => opened = index,
                  secondary: IconButton(
                    tooltip: loc.homeAddToList,
                    onPressed: () => added = index,
                    icon: const Icon(Icons.add),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 350));
      expect(controller.page, 0);
      final badge = find.byType(NovaDayBadge);
      final corner = tester.getRect(badge);
      expect(corner.size, const Size.square(48));
      final hero = tester.getRect(find.byType(PageView));
      expect(corner.left - hero.left, AppSpacing.sm);
      expect(corner.top - hero.top, AppSpacing.sm);
      expect(
        corner.overlaps(tester.getRect(find.text('Frieren: Beyond Journey’s End 0'))),
        isFalse,
      );
      expect(corner.overlaps(tester.getRect(find.byIcon(Icons.add))), isFalse);
      expect(
        corner.overlaps(tester.getRect(find.text('Not yet rated'))),
        isFalse,
      );
      await tester.tapAt(corner.center);
      expect(opened, 0);
      opened = null;
      await tester.dragFrom(corner.center, const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(controller.page, 1);
      expect(changed, 1);
      expect(tester.getRect(badge), corner);
      final loc = AppLocalizations.of(
        tester.element(find.byType(CatalogCarousel)),
      );
      await tester.tap(find.byTooltip(loc.homeAddToList));
      expect(added, 1);
      expect(opened, isNull);
      await tester.tap(find.text('Frieren: Beyond Journey’s End 1'));
      expect(opened, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('Explore language spotlight leaves its poster and rating clear', (
    tester,
  ) async {
    final anime = SubIndoAnime(
      animeId: 'spring',
      title: 'Spring',
      poster: '',
      score: '8.3',
    );
    SubIndoAnime? opened;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.dark),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: NovaEventScope(
            now: () => DateTime.utc(2027, 1, 1),
            child: SubIndoSpotlight(
              items: [anime],
              count: 1,
              eyebrow: 'Anime',
              onOpen: (value) => opened = value,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final badge = tester.getRect(find.byType(NovaDayBadge));
    expect(badge.size, const Size.square(64));
    expect(badge.overlaps(tester.getRect(find.byType(FluentPoster))), isFalse);
    expect(badge.overlaps(tester.getRect(find.text('8.3'))), isFalse);
    await tester.tapAt(badge.center);
    expect(opened, anime);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'A cached, offscreen spotlight stays put and resumes when visible',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(840, 375);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final scroll = ScrollController();
      final controller = PageController();
      final page = ValueNotifier(0);
      addTearDown(scroll.dispose);
      addTearDown(controller.dispose);
      addTearDown(page.dispose);
      int? opened;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.dark),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: page,
                    builder: (context, value, _) => CatalogCarousel(
                      controller: controller,
                      page: value,
                      count: 3,
                      interval: const Duration(seconds: 2),
                      onPageChanged: (index) => page.value = index,
                      builder: (context, index) => CatalogSpotlight(
                        artwork: const ColoredBox(color: Colors.black),
                        title: 'Series $index',
                        eyebrow: 'Trending',
                        action: 'Details',
                        onOpen: () => opened = index,
                      ),
                    ),
                  ),
                  const SizedBox(height: 800),
                ],
              ),
            ),
          ),
        ),
      );
      scroll.jumpTo(480);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(page.value, 0);
      scroll.jumpTo(0);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(page.value, 1);
      await tester.tap(find.text('Series 1'));
      expect(opened, 1);
      final labels = MaterialLocalizations.of(
        tester.element(find.byType(CatalogCarousel)),
      );
      await tester.tap(find.byTooltip(labels.nextPageTooltip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(page.value, 2);
      expect(opened, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
