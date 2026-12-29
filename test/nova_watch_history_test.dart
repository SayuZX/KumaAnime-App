import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/ui/models/providers/subIndoDetails.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/animeSpecificPreference.dart';
import 'package:kumaanime/core/data/downloadHistory.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/data/subIndoWatched.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/player/services/watch_progress.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/library/androidLibraryPage.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/pages/history.dart';
import 'package:kumaanime/ui/pages/library.dart';
import 'package:kumaanime/ui/pages/search.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitle.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:material_ui/material_ui.dart';

class _OfflineEnglish extends EnglishSource {
  @override
  Future<SubIndoAnimeDetail> getDetail(String animeId) async =>
      throw const SocketException('Offline');
}

PlayerDataProvider _player({int id = 42, String? contentId}) {
  final stream = VideoStream(
    url: 'local',
    quality: '720p',
    server: 'A',
    backup: false,
  );
  final player = PlayerDataProvider(
    initialStreams: [stream],
    initialStream: stream,
    epLinks: [
      for (var i = 1; i <= 26; ++i)
        EpisodeDetails(episodeLink: '$i', episodeNumber: i),
    ],
    showTitle: 'Polar night',
    selectedSource: 'A',
    showId: id,
    contentId: contentId,
    startIndex: 0,
    altDatabases: const [],
    lastWatchDuration: null,
    totalEpisodes: 26,
  );
  addTearDown(player.dispose);
  return player;
}

void main() {
  late Directory directory;
  late Box box;
  late Box legacy;
  final history = WatchHistory.instance;
  const title = WatchHistoryEntry(
    id: 42,
    title: 'Polar night',
    coverImage: '',
    totalEpisodes: 26,
    watched: 0,
    episode: 1,
    fraction: .4,
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('nova-history-');
    Hive.init(directory.path);
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    legacy = await Hive.openBox(HiveBox.animeInfo.boxName);
    await DownloadHistory.initBox();
    storedUserData = null;
    currentUserSettings = SettingsModal(
      database: Databases.mal,
      reduceMotion: true,
      listLayout: 'list',
    );
    appTheme = AppColors.dark;
    ResumeSession.notifier.value = null;
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
    currentUserSettings = null;
    ResumeSession.notifier.value = null;
  });

  test('legacy rows retain order, latest duplicates, title-only records and unknown metadata', () async {
    final old = [
      {'title': 'Old', 'id': 42, 'watched': 1},
      {'title': 'One shot', 'watched': '3'},
      {
        'title': 'Newest',
        'id': '42',
        'watched': '2',
        'rating': '8.4',
        'updatedAt': 900,
        'extra': true,
      },
      {'title': 'Other', 'id': 25, 'watched': 5},
      null,
    ];
    await box.put('watching', old);
    final items = await history.recent();
    expect(items.map((e) => e.title), ['Newest', 'Other', 'One shot']);
    expect(items.first.watched, 2);
    expect(items.first.rating, 8.4);
    expect(box.get('watching'), old);
    await history.record(title);
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    final reopened = await history.recent();
    expect(reopened.map((e) => e.title), ['Polar night', 'Other', 'One shot']);
    expect(reopened.first.rating, 8.4);
    expect((box.get('watching') as List).last['extra'], true);
    await history.remove(reopened.last);
    expect((await history.recent()).map((e) => e.id), [42, 25]);
  });

  test(
    'legacy percentages survive the old LRU and never reappear after removal',
    () async {
      final original = {
        '42': {
          'lastWatchDuration': {1: 34.5, '2': 58},
          'lastAccessed': 1,
        },
      };
      await legacy.put('animeSpecificPreference', original);
      final positions = await history.percentages(title.key);
      expect(positions, {1: 34.5, 2: 58.0});
      expect(legacy.get('animeSpecificPreference'), original);
      await history.record(title);
      for (var i = 100; i <= 140; ++i) {
        await saveAnimeSpecificPreference(
          '$i',
          AnimeSpecificPreference(preferredProvider: 'A'),
        );
      }
      expect(
        (legacy.get('animeSpecificPreference') as Map).containsKey('42'),
        isFalse,
      );
      expect(await history.percentages(title.key), {1: 40.0, 2: 58.0});
      await legacy.put('animeSpecificPreference', original);
      await ResumeSession.save({'showId': 71});
      await history.remove(title);
      expect(ResumeSession.notifier.value?['showId'], 71);
      expect(await WatchHistory().percentages(title.key), isEmpty);
      await history.record(title);
      await ResumeSession.save({'showId': 42});
      await history.remove(title);
      expect(ResumeSession.notifier.value, isNull);
      expect(box.get('resumeSession'), isNull);
    },
  );

  test(
    'the external tracker cannot change the local episode or page',
    () async {
      await history.record(
        const WatchHistoryEntry(
          id: 42,
          title: 'Polar night',
          coverImage: '',
          watched: 24,
          episode: 25,
          fraction: .5,
        ),
      );
      final info = InfoProvider(42);
      addTearDown(info.dispose);
      await info.getWatched();
      info.paginate(_player().epLinks);
      info.refreshListStatus('COMPLETED', 26);
      expect(info.trackerProgress, 26);
      expect(info.nextEpisode, 24);
      expect(info.currentPageIndex, 1);
      expect(info.lastWatchedDurationMap[25], 50);
      info.refreshListStatus(null, 0);
      expect(info.watched, 24);
      await info.removeHistory();
      await info.getWatched();
      expect(info.started, isFalse);
      expect(info.currentPageIndex, 0);
      expect(info.lastWatchedDurationMap, isEmpty);
    },
  );

  test('player writes before 75%, resumes across launches and ends at 90% without login', () async {
    final player = _player();
    final progress = WatchProgress();
    Future<void> save(int ms) async {
      final recorded = Completer<void>();
      void changed() => recorded.complete();
      history.revision.addListener(changed);
      progress.save(player, ms, 100000);
      await recorded.future.timeout(const Duration(seconds: 3));
      history.revision.removeListener(changed);
      await ResumeSession.load();
    }

    await save(10000);
    expect((await history.recent()).single.inProgress, isTrue);
    expect(
      await WatchProgress().resumePercentage(player, 0, enabled: true),
      10,
    );
    await save(75000);
    expect((await history.recent()).single.watched, 1);
    expect(ResumeSession.notifier.value?['progress'], .75);
    await save(90000);
    expect(await WatchProgress().resumePercentage(player, 0, enabled: true), 0);
    expect(ResumeSession.notifier.value, isNull);
    expect((await history.recent()).single.canResume, isFalse);
  });

  test(
    'source namespaces and catalog ids remain distinct after deletion',
    () async {
      await history.record(title);
      final data = _player(id: 0, contentId: 'id:42');
      final progress = WatchProgress();
      progress.save(data, 20000, 100000);
      await progress.resumePercentage(data, 1, enabled: true);
      expect((await history.recent()).map((item) => item.key), [
        'source:id:42',
        'id:42',
      ]);
      expect(
        await WatchProgress().resumePercentage(data, 0, enabled: true),
        20,
      );
      expect((await SubIndoWatched.progress('id:42')).$2, 1);
      await SubIndoWatched.reset('id:42');
      expect(await history.percentages('source:id:42'), isEmpty);
      expect((await history.recent()).single.key, title.key);
      expect(await history.percentages(title.key), {1: 40.0});
    },
  );

  test(
    'English episodes remain accessible when the catalog is offline',
    () async {
      await history.record(
        const WatchHistoryEntry(
          id: 0,
          sourceKey: 'en:17',
          sourceId: EnglishSource.sourceId,
          title: 'Coast',
          coverImage: '',
          totalEpisodes: 7,
          watched: 3,
          episode: 4,
          fraction: .25,
        ),
      );
      final model = SubIndoDetails(_OfflineEnglish(), '17');
      addTearDown(model.dispose);
      await model.load();
      expect(model.detail!.title, 'Coast');
      expect(model.detail!.episodeList[3].episodeLink, '17::4::Coast');
      expect(model.detail!.episodeList.last.episodeNumber, 7);
      expect(await history.percentages('source:en:17'), {4: 25.0});
    },
  );

  Future<void> useMemoryStorage(WidgetTester tester) async {
    await tester.runAsync(Hive.close);
    for (final name in [
      HiveBox.kumaanime,
      HiveBox.animeInfo,
      HiveBox.downloadHistory,
    ]) {
      await Hive.openBox(name.boxName, bytes: Uint8List(0));
    }
  }

  for (final mobile in [true, false]) {
    testWidgets(
      'subtitle preview retains language and font on ${mobile ? 'phone' : 'desktop'}',
      (tester) async {
        await useMemoryStorage(tester);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = mobile
            ? const Size(375, 812)
            : const Size(1100, 650);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubtitleSettingPage(android: mobile),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Japanese'));
        await tester.pumpAndSettle();
        final loc = AppLocalizations.of(
          tester.element(find.byType(SubtitleSettingPage)),
        );
        await tester.tap(find.byTooltip(loc.subPreviewMode));
        await tester.pumpAndSettle();
        expect(find.text('2'), findsOneWidget);
        await tester.tap(find.text('2'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byTooltip(loc.subPreviewMode), findsOneWidget);
        final settings =
            (await UserPreferences.getUserPreferences()).subtitleSettings!;
        expect(settings.defaultLanguage, 'Jepang');
        expect(settings.fontFamily, 'Rubik');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final (name, page, width, height) in const [
    ('Library', AndroidLibraryPage(), 375.0, 812.0),
    ('Desktop', LibraryPage(isTab: true), 1200.0, 760.0),
    ('History', HistoryPage.android(), 812.0, 375.0),
    ('Search', Search.android(), 375.0, 812.0),
  ]) {
    testWidgets('$name observes offline first-episode progress and removal', (
      tester,
    ) async {
      await useMemoryStorage(tester);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const render = bool.fromEnvironment('NOVA_HISTORY_RENDER');
      if (render) {
        await tester.runAsync(() async {
          for (final weight in ['Regular', 'Bold']) {
            await (FontLoader('NotoSans')..addFont(
                  rootBundle.load('lib/assets/fonts/NotoSans-$weight.ttf'),
                ))
                .load();
          }
        });
      }
      final key = GlobalKey();
      await history.record(title);
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(
              name == 'History' ? AppColors.light : appTheme,
            ),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: page),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.text(title.title), findsWidgets);
      if (render) {
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final frame = await boundary.toImage();
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          frame.dispose();
          final file = await File('output/nova-ui/history-$name.png')
              .create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      if (name == 'Search') {
        await tester.enterText(find.byType(TextField), 'POLAR');
        await tester.pump();
        await tester.pump();
        expect(find.text(title.title), findsWidgets);
      }
      await tester.runAsync(() => history.remove(title));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pump();
      expect(find.text(title.title), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
