import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/commons/types.dart' show HomePageList;
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/design_system/decorations/decoration_settings.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_draft.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/android/logic/quickListActions.dart';
import 'package:kumaanime/ui/android/pages/home/androidHomePage.dart';
import 'package:kumaanime/ui/android/pages/search/androidSearchPage.dart';
import 'package:kumaanime/ui/android/pages/library/androidLibraryPage.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/models/providers/mainNavProvider.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _PendingConnection extends MainNavProvider {
  final connection = Completer<bool>();
  @override
  Future<bool> isConnectedToInternet() => connection.future;
}

const _art = 'https://home.invalid/local-banner.jpg';
const _captureDir = String.fromEnvironment('NOVA_HOME_CAPTURE_DIR');

class _OfflineMusic extends MusicRepository {
  @override
  Future<List<MusicTrack>> loadShelfTracks(
    String query, {
    bool refresh = false,
  }) async => const [];
}

class _Session extends MusicController {
  _Session(Box box) : super(storage: box, repository: _OfflineMusic());

  @override
  final current = MusicTrack.youtube(
    videoId: 'studio12345',
    title: 'Soundtrack for a very long journey home',
    artist: 'Nova Studio',
    art: _art,
    seconds: 180,
  );
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  if (_captureDir.isEmpty) return;
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final output = File('$_captureDir/home-$name.png');
    await output.parent.create(recursive: true);
    await output.writeAsBytes(png!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await SeasonalCalendar.load();
    final fonts = FontLoader('NotoSans');
    for (final weight in ['Regular', 'Bold']) {
      fonts.addFont(rootBundle.load('lib/assets/fonts/NotoSans-$weight.ttf'));
    }
    await fonts.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  late Box storage;
  late MainNavProvider feed;
  late MusicController music;

  setUp(() async {
    for (final box in [
      HiveBox.kumaanime,
      HiveBox.misc,
      HiveBox.animeInfo,
      HiveBox.downloadHistory,
    ]) {
      await Hive.openBox(box.boxName, bytes: Uint8List(0));
    }
    storage = Hive.box(HiveBox.kumaanime.boxName);
    FlutterSecureStorage.setMockInitialValues({});
    currentUserSettings = SettingsModal(darkMode: true);
    appTheme = AppColors.dark;
    feed = _PendingConnection();
    music = MusicController(storage: storage, repository: _OfflineMusic());
  });

  tearDown(() async {
    music.dispose();
    feed.dispose();
    await Hive.close();
  });

  test(
    'history updates before connection check completes, including removal',
    () async {
      const item = WatchHistoryEntry(
        id: 154587,
        title: 'Frieren',
        coverImage: '',
        watched: 2,
        totalEpisodes: 28,
      );
      await WatchHistory.instance.record(item);
      final first = Completer<void>();
      final removed = Completer<void>();
      feed.addListener(() {
        if (feed.recentlyWatched.items.isNotEmpty && !first.isCompleted)
          first.complete();
        if (feed.recentlyWatched.items.isEmpty &&
            first.isCompleted &&
            !removed.isCompleted)
          removed.complete();
      });
      unawaited(feed.init());
      await first.future.timeout(const Duration(seconds: 2));
      expect(feed.recentlyWatched.items.single.watched, 2);
      await WatchHistory.instance.remove(item);
      await removed.future.timeout(const Duration(seconds: 2));
      expect(feed.recentlyWatched.items, isEmpty);
    },
  );

  for (final (width, height, scale, dark, session) in const [
    (320, 710, 1.0, true, true),
    (393, 852, 1.0, false, false),
    (430, 932, 1.0, true, true),
    (360, 800, 1.0, true, false),
    (412, 915, 1.3, false, true),
    (360, 800, 2.0, true, true),
    (800, 1120, 1.3, true, false),
    (812, 375, 1.0, false, false),
  ]) {
    final name = '${width}x$height-${dark ? 'dark' : 'light'}-$scale';
    testWidgets('Home shell $name: scroll, Library and back', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
      tester.view.viewPadding = tester.view.padding;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      currentUserSettings = SettingsModal(
        darkMode: dark,
        themeMode: dark ? 'dark' : 'light',
        reduceMotion: scale > 1,
      );
      if (session) {
        music.dispose();
        music = _Session(storage);
      }
      final appearance = AppProvider();
      addTearDown(appearance.dispose);
      final prefs = NChatSettings.instance..attach(storage, null);
      addTearDown(prefs.detach);
      final landscape = width > height;
      final content =
          width - (landscape ? AppSpacing.navRailWidth + AppSpacing.md : 0);
      final imageWidth = content - 2 * AppSpacing.gutter(content.toDouble());
      final cacheKey = await ResizeImage.resizeIfNeeded(
        (imageWidth / 32).ceil() * 32,
        null,
        const CachedNetworkImageProvider(_art),
      ).obtainKey(ImageConfiguration.empty);
      final artKeys = <Object>[
        cacheKey,
        if (session)
          await ResizeImage.resizeIfNeeded(
            64,
            null,
            const CachedNetworkImageProvider(_art),
          ).obtainKey(ImageConfiguration.empty),
        if (session)
          await const ResizeImage(
            CachedNetworkImageProvider(_art),
            width: 16,
            height: 16,
          ).obtainKey(ImageConfiguration.empty),
      ];
      await tester.runAsync(() async {
        final bytes = File('lib/assets/images/profile_banner.jpg')
            .readAsBytesSync();
        final image = await decodeImageFromList(bytes);
        for (final key in artKeys) {
          imageCache.putIfAbsent(
            key,
            () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image.clone())),
            ),
          );
        }
        image.dispose();
      });
      addTearDown(() => artKeys.forEach(imageCache.evict));
      const title = 'A Letter from the Other Side of the Sky: Chapter One';
      for (final (id, label) in [(1, title), (2, 'New horizons')]) {
        feed.trendingList.add(
          TrendingResult(
            id: id,
            title: {'english': label},
            cover: '',
            banner: _art,
            genres: ['Adventure', 'Fantasy', 'Drama'],
            rating: 85,
          ),
        );
      }
      feed.recentlyWatched.replace([
        const WatchHistoryEntry(
          id: 3,
          title: 'The morning before the first train',
          coverImage: '',
          watched: 11,
          totalEpisodes: 26,
        ),
      ]);
      for (final (id, label) in [(2, 'New horizons'), (4, 'Two stations')]) {
        feed.recentlyUpdatedListData.add(
          RecentlyUpdatedResult(
            id: id,
            title: {'english': label},
            episode: 12,
            type: 'ANIME',
            cover: '',
            banner: null,
            genres: ['Adventure'],
            releaseStatus: 'FINISHED',
          ),
        );
      }
      for (final (id, label) in [
        (4, 'Two stations'),
        (5, 'Solstice'),
        (5, 'Solstice'),
      ]) {
        feed.recommendedListData.add(
          AnilistRecommendations(
            id: id,
            title: {'english': label},
            cover: '',
            rating: 8.2,
          ),
        );
      }
      feed.currentlyAiring.replace([
        HomePageList(
          coverImage: '',
          rating: null,
          title: {'english': 'Solstice'},
          id: 5,
        ),
      ]);
      feed.plannedList.replace([
        HomePageList(
          coverImage: '',
          rating: null,
          title: {'english': 'Winter garden'},
          id: 6,
        ),
      ]);
      Widget app(Widget home) => RepaintBoundary(
        key: key,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: appearance),
            ChangeNotifierProvider.value(value: feed),
            ChangeNotifierProvider.value(value: music),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appearance.materialTheme,
            locale: const Locale('id'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: scale > 1,
              ),
              child: NovaEventScope(
                now: () => DateTime.utc(2027, 1, 1),
                child: child!,
              ),
            ),
            home: home,
          ),
        ),
      );
      final draft = AppearanceDraft(null);
      addTearDown(draft.dispose);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                child: NovaDecorationSettings(draft: draft),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      await _capture(tester, key, '$name-events');
      if (_captureDir.isNotEmpty) {
        final event = SeasonalCalendar.bundled.on(DateTime.utc(2027, 1, 1)).single;
        await tester.runAsync(() => precacheImage(
          ExactAssetImage(event.asset), tester.element(find.byType(Scaffold)),
        ));
      }
      if (width == 393) await appearance.applyAccentColor(0xffa13563);
      await tester.pumpWidget(app(const AndroidShell()));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await _capture(tester, key, '$name-top');
      final hero = find.byType(CatalogCarousel);
      final badge = tester.getRect(
        find.descendant(of: hero, matching: find.byType(NovaDayBadge)),
      );
      expect(badge.width, inInclusiveRange(48, 64));
      for (final label in [title, '8.5']) {
        final caption = find.descendant(of: hero, matching: find.text(label));
        expect(badge.overlaps(tester.getRect(caption)), isFalse);
      }
      final loc = AppLocalizations.of(
        tester.element(find.byType(AndroidHomePage)),
      );
      final navbar = find.byType(landscape ? NovaGlassRail : AndroidNavBar);
      if (scale == 1 && !landscape) {
        expect(
          find.byWidgetPredicate(
            (w) => w is Tooltip && w.message == loc.navLibrary,
          ),
          findsOneWidget,
        );
        if (width >= 360)
          expect(find.text(loc.navLibraryCompact), findsOneWidget);
        final add = find.byTooltip(loc.homeAddToList);
        await tester.tap(add);
        await tester.pump();
        expect((await localBookmarks()).single.id, 1);
        await tester.tap(add);
        await tester.pump();
        expect((await localBookmarks()).single.id, 1);
      }
      expect(navbar, findsOneWidget);
      expect(
        find.byType(MusicMiniPlayer),
        session ? findsOneWidget : findsNothing,
      );
      final scrollable = find
          .descendant(
            of: find.byType(AndroidHomePage),
            matching: find.byType(Scrollable),
          )
          .first;
      final scroll = tester.state<ScrollableState>(scrollable).position;
      if (width == 360 && scale == 1) {
        await tester.scrollUntilVisible(
          find.text('Solstice'),
          230,
          scrollable: scrollable,
        );
        await tester.pump();
        final recommendations = find.ancestor(
          of: find.text(loc.discoverRecommended),
          matching: find.byType(AppRail),
        );
        expect(tester.widget<AppRail>(recommendations).itemCount, 1);
        expect(
          tester
              .widget<AndroidPosterCard>(
                find.descendant(
                  of: recommendations,
                  matching: find.byType(AndroidPosterCard),
                ),
              )
              .id,
          5,
        );
        expect(find.text(loc.discoverThisSeason), findsNothing);
        await Scrollable.ensureVisible(
          tester.element(recommendations),
          alignment: .5,
        );
        await tester.pump();
        await _capture(tester, key, '$name-recommendations');
      }
      for (
        var i = 0;
        i < 12 && find.text('Winter garden').evaluate().isEmpty;
        i++
      ) {
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump(const Duration(milliseconds: 350));
      await _capture(tester, key, '$name-end');
      final last = find.text('Winter garden');
      expect(last, findsOneWidget);
      final lastBottom = tester
          .getBottomLeft(
            find.ancestor(of: last, matching: find.byType(AndroidPosterCard)),
          )
          .dy;
      if (session || !landscape) {
        expect(
          lastBottom,
          lessThan(
            tester
                .getTopLeft(session ? find.byType(MusicMiniPlayer) : navbar)
                .dy,
          ),
        );
      }
      if (session) {
        expect(
          tester.getBottomLeft(find.byType(MusicMiniPlayer)).dy,
          lessThan(tester.getTopLeft(navbar).dy),
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        await tester.pump();
        expect(navbar, findsNothing);
        expect(find.byType(MusicMiniPlayer), findsNothing);
        tester.view.resetViewInsets();
        await tester.pump();
        expect(navbar, findsOneWidget);
        expect(find.byType(MusicMiniPlayer), findsOneWidget);
      }
      final distanceFromEnd = scroll.extentAfter;
      final library = find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == loc.navLibrary,
      );
      await tester.tap(library);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AndroidLibraryPage), findsOneWidget);
      if (width == 360 && scale == 1) {
        await tester.tap(find.text(loc.libWatchlist));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(find.text(title), findsOneWidget);
        expect(
          await addToPlanned(11, 'After midnight', ''),
          QuickListResult.added,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('After midnight'), findsOneWidget);
      }
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AndroidHomePage), findsOneWidget);
      expect(scroll.extentAfter, closeTo(distanceFromEnd, 1));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  test(
    'an unreadable local watchlist cannot be overwritten or reported as added',
    () async {
      await storage.put('bookmarks', 'unreadable');
      expect(
        await addToPlanned(11, 'After midnight', ''),
        QuickListResult.failed,
      );
      expect(storage.get('bookmarks'), 'unreadable');
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'Home: search, back, shortcuts, carousel and accessibility (reduce: $reduced)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(375, 720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final (id, title) in [(154587, 'Frieren'), (1, 'Cowboy Bebop')]) {
          feed.trendingList.add(
            TrendingResult(
              id: id,
              title: {'english': title},
              cover: '',
              banner: null,
              genres: ['Adventure'],
              rating: null,
            ),
          );
        }
        await tester.runAsync(
          () => WatchHistory.instance.record(
            const WatchHistoryEntry(
              id: 154587,
              title: 'Frieren',
              coverImage: '',
              watched: 2,
              totalEpisodes: 28,
            ),
          ),
        );
        unawaited(feed.init());
        feed.recommendedListData.add(
          AnilistRecommendations(
            id: 20,
            title: {'english': 'Naruto'},
            cover: '',
            rating: 8.2,
          ),
        );
        feed.recentlyUpdatedListData.addAll([
          for (final entry in feed.trendingList)
            RecentlyUpdatedResult(
              id: entry.id,
              title: entry.title,
              episode: 1,
              type: 'ANIME',
              cover: '',
              banner: null,
              genres: entry.genres,
              releaseStatus: 'FINISHED',
            ),
          RecentlyUpdatedResult(
            id: 20,
            title: {'english': 'Naruto'},
            episode: 3,
            type: 'ANIME',
            cover: '',
            banner: null,
            genres: ['Adventure'],
            releaseStatus: 'FINISHED',
          ),
        ]);
        var musicVisits = 0;
        currentUserSettings = SettingsModal(
          darkMode: !reduced,
          reduceMotion: reduced,
        );
        appTheme = reduced ? AppColors.light : AppColors.dark;
        final key = GlobalKey();
        Future<void> capture(String page) async {
          if (_captureDir.isNotEmpty) {
            return _capture(tester, key, '${reduced ? 'large' : 'dark'}-$page');
          }
          if (!const bool.fromEnvironment('NOVA_HOME_CAPTURE')) return;
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            final output = File(
              'output/nchat/home-${reduced ? 'large' : 'dark'}-$page.png',
            );
            await output.parent.create(recursive: true);
            await output.writeAsBytes(png!.buffer.asUint8List());
          });
        }

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: feed),
                ChangeNotifierProvider.value(value: music),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(appTheme),
                locale: const Locale('en'),
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: reduced,
                    textScaler: TextScaler.linear(reduced ? 2 : 1),
                  ),
                  child: child!,
                ),
                home: Scaffold(
                  body: AndroidHomePage(onMusicPressed: () => musicVisits++),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        await capture('feed');
        await tester.tap(find.text('Music'));
        await tester.pump(const Duration(milliseconds: 130));
        expect(musicVisits, 1);
        final spotlight = find.byType(CatalogSpotlight);
        final carousel = find.byType(CatalogCarousel);
        final loc = AppLocalizations.of(tester.element(carousel));
        for (final playback in [
          find.text(loc.homeWatch),
          find.byTooltip(loc.dlPause),
          find.byTooltip(loc.dlResume),
          find.byType(LinearProgressIndicator),
        ]) {
          expect(
            find.descendant(of: carousel, matching: playback),
            findsNothing,
          );
        }
        expect(find.byTooltip(loc.homeAddToList), findsOneWidget);
        expect(
          tester.getBottomLeft(spotlight.first).dy,
          lessThan(tester.getTopLeft(find.text('Music')).dy),
        );
        await tester.ensureVisible(spotlight.first);
        await tester.pump(const Duration(seconds: 8));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.descendant(
            of: spotlight,
            matching: find.text(reduced ? 'Frieren' : 'Cowboy Bebop'),
          ),
          findsOneWidget,
        );
        expect(find.text(loc.filmTitle), findsOneWidget);
        expect(find.text(loc.nvSeries), findsNothing);
        await tester.tap(find.byTooltip(loc.cbDiscover));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.text(loc.nvSeries), findsOneWidget);
        expect(find.text(loc.nvComics).hitTestable(), findsOneWidget);
        await capture('browse');
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.text(loc.nvSeries), findsNothing);
        await tester.tap(
          find.text(reduced ? loc.searchTitle : loc.nvSearch),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        expect(find.byType(AndroidSearchPage), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump();
        expect(find.byType(AndroidSearchPage), findsNothing);
        expect(find.byType(AndroidHomePage), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
