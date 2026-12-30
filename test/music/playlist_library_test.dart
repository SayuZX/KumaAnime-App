import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/services/playlist_details.dart';
import 'package:kumaanime/features/music/services/playlist_view.dart';
import 'package:kumaanime/features/music/widgets/playlist_tools.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'music_fixtures.dart';

const _widgetTimeout = Timeout(Duration(seconds: 15));
const _legacy = {
  'id': 'old123',
  'title': 'Earlier recording',
  'artist': 'Studio',
  'seconds': 180,
  'path': '/old',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ImageInfo poster;
  late Box box;
  late MusicController music;
  late List<Uri> requests;

  MusicController open() => MusicController(
    storage: box,
    playback: FocusBridge(),
    repository: FixtureRepository(
      dataApi: YouTubeDataApiClient(
        apiKey: 'test_key',
        client: MockClient((request) async {
          final uri = request.url;
          requests.add(uri);
          final items = switch (uri.pathSegments.last) {
            'search' => [
              {
                'id': {'videoId': 'soundtrackB'},
              },
            ],
            'videos' => [
              {
                'id': 'soundtrackB',
                'snippet': {
                  'title': 'New recording',
                  'channelTitle': 'Studio',
                  'categoryId': '10',
                },
                'status': {'privacyStatus': 'public', 'embeddable': true},
                'contentDetails': {'duration': 'PT3M'},
              },
            ],
            'playlists' => [
              {
                'id': 'PLRoadTrip',
                'snippet': {'title': 'Road trip', 'channelTitle': 'Channel'},
                'status': {'privacyStatus': 'public'},
                'contentDetails': {'itemCount': 1},
              },
            ],
            'playlistItems' => [
              {
                'snippet': {'position': 0},
                'contentDetails': {'videoId': 'soundtrackB'},
                'status': {'privacyStatus': 'public'},
              },
            ],
            _ => fail('Unexpected resource'),
          };
          return http.Response(jsonEncode({'items': items}), 200);
        }),
      ),
    ),
  );

  setUpAll(() async {
    poster = ImageInfo(image: await createTestImage(cache: false));
    addTearDown(poster.dispose);
  });

  Future<void> seedLibrary(Box storage) async {
    box = storage;
    addTearDown(() => box.close());
    currentUserSettings = SettingsModal.fromMap({});
    appTheme = AppColors.dark;
    requests = [];
    await box.putAll({
      'music.youtube.playlists': {
        'Imported': [_legacy, soundtracks().first.toMap(), _legacy],
      },
      'music.youtube.favorites': [_legacy],
      'music.youtube.history': [_legacy],
    });
    music = open();
    addTearDown(() => music.dispose());
  }

  Future<Directory> diskLibrary() async {
    final dir = await Directory.systemTemp.createTemp('nova-playlist');
    addTearDown(() => dir.delete(recursive: true));
    await seedLibrary(await Hive.openBox('playlists', path: dir.path));
    return dir;
  }

  Future<void> prepareWidget(WidgetTester tester) async {
    // Controller writes must finish on the widget test's fake clock.
    await seedLibrary(await Hive.openBox('playlists', bytes: Uint8List(0)));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final keys = <Object>[];
    for (final track in soundtracks()) {
      for (final width in [64, 224]) {
        final key = await ResizeImage.resizeIfNeeded(
          width,
          null,
          CachedNetworkImageProvider(track.art),
        ).obtainKey(ImageConfiguration.empty);
        imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(Future.value(poster.clone())),
        );
        keys.add(key);
      }
    }
    addTearDown(() {
      for (final key in keys) {
        imageCache.evict(key);
      }
    });
  }

  Widget host(Widget child) => ChangeNotifierProvider.value(
    value: music,
    child: MaterialApp(
      theme: AppTheme.build(appTheme),
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );

  test(
    'sort and search keep the selected occurrence in the original playlist',
    () {
      final first = testVideo('soundtrackA', title: 'Zoom', artist: 'Amber');
      final second = testVideo('soundtrackB', title: 'Arc', artist: 'Zest');
      final source = [first, second, first];
      final title = PlaylistView(source, sort: PlaylistSort.title);
      expect(title.tracks, [second, first, first]);
      expect(title.originalIndex(2), 2);
      final artist = PlaylistView(source, sort: PlaylistSort.artist);
      expect(artist.tracks, [first, first, second]);
      expect(artist.originalIndex(1), 2);
      final query = PlaylistView(source, query: 'AMBer  zoo');
      expect(query.originalIndex(1), 2);
      expect(source, [first, second, first]);
      final dated = [
        first.withAddedAt(DateTime.utc(2026, 1, 2)),
        second.withAddedAt(DateTime.utc(2026, 1, 5)),
        first.withAddedAt(DateTime.utc(2026, 1)),
        second,
      ];
      final newest = PlaylistView(dated, sort: PlaylistSort.newest);
      final oldest = PlaylistView(dated, sort: PlaylistSort.oldest);
      expect(newest.tracks, [dated[1], dated[0], dated[2], dated[3]]);
      expect(oldest.tracks, [dated[2], dated[0], dated[1], dated[3]]);
    },
  );

  test('date added and favorite survive rename, a storage reopen and manual reorder', () async {
    final dir = await diskLibrary();
    final items = soundtracks();
    music.createPlaylist('Daily');
    music.addPlaylistTracks('Daily', [items.first, items.last, items.first]);
    final added = music.playlists['Daily']!.first.addedAt;
    expect(added, isNotNull);
    music.playlistDetails.toggleFavorite('Daily');
    music.renamePlaylist('Daily', 'Weekend');
    music.reorderPlaylist('Weekend', 0, 1);
    music.dispose();
    await box.close();
    box = await Hive.openBox('playlists', path: dir.path);
    music = open();
    expect(music.playlistDetails.isFavorite('Weekend'), isTrue);
    expect(music.playlistDetails.isFavorite('Daily'), isFalse);
    final restored = music.playlists['Weekend']!;
    expect(restored.map((track) => track.id), [items.last.id, items.first.id]);
    expect(
      restored.last.addedAt!.millisecondsSinceEpoch,
      added!.millisecondsSinceEpoch,
    );
    final mixed = [music.history.single, restored.last];
    expect(
      PlaylistView(mixed, sort: PlaylistSort.newest).tracks.first.id,
      items.first.id,
    );
    expect(
      PlaylistView(mixed, sort: PlaylistSort.oldest).tracks.last.isYouTube,
      isFalse,
    );
    music.deletePlaylist('Weekend');
    expect(music.playlistDetails.isFavorite('Weekend'), isFalse);
  });

  test('cover is retained privately and removed only when the last duplicate is deleted', () async {
    final dir = await diskLibrary();
    final details = MusicPlaylistDetails(box, support: () async => dir);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final pending = details.setCover('Removed while decoding', png);
    details.delete('Removed while decoding');
    await pending;
    expect(details.cover('Removed while decoding'), isNull);
    await details.setCover('One', png);
    final stored = details.cover('One')!;
    expect(await File(stored).exists(), isTrue);
    expect(stored, startsWith(dir.path));
    details.duplicateCover('One', 'Two');
    details.delete('One');
    await box.flush();
    expect(await File(stored).exists(), isTrue);
    expect(details.cover('Two'), stored);
    details.dispose();
    final reopened = MusicPlaylistDetails(box, support: () async => dir);
    addTearDown(reopened.dispose);
    await pumpEventQueue();
    expect(reopened.cover('Two'), stored);
    await reopened.removeCover('Two');
    expect(reopened.cover('Two'), isNull);
    expect(await File(stored).exists(), isFalse);
  });

  testWidgets(
    'multi-add commits only selected songs and keeps originals intact',
    (tester) async {
      await prepareWidget(tester);
      music.createPlaylist('Source', soundtracks());
      music.createPlaylist('Destination');
      await tester.pumpWidget(
        host(
          const MusicCollectionPage(
            localPlaylistName: 'Destination',
            initialTitle: 'Destination',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add songs'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      expect(music.playlists['Destination'], isEmpty);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(music.playlists['Destination']!.map((track) => track.id), [
        'soundtrackA',
        'soundtrackB',
      ]);
      expect(music.playlists['Source']!.map((track) => track.id), [
        'soundtrackA',
        'soundtrackB',
      ]);
      expect(requests, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: _widgetTimeout,
  );

  testWidgets(
    'filtered removal targets the matching song, not its visible index',
    (tester) async {
      await prepareWidget(tester);
      music.createPlaylist('Friday', soundtracks());
      await tester.pumpWidget(
        host(
          const MusicCollectionPage(
            localPlaylistName: 'Friday',
            initialTitle: 'Friday',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search within playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Soundtrack B');
      await tester.pumpAndSettle();
      expect(find.text('Soundtrack A'), findsNothing);
      final options = find.byTooltip('Track options');
      await tester.ensureVisible(options);
      await tester.tap(options);
      await tester.pumpAndSettle();
      final remove = find.text('Remove from Friday');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(music.playlists['Friday']!.single.id, 'soundtrackA');
      expect(find.text('No matching songs in this playlist.'), findsOneWidget);
      expect(requests, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: _widgetTimeout,
  );

  testWidgets(
    'playback starts at the selected occurrence and shuffle never queues unavailable songs',
    (tester) async {
      await prepareWidget(tester);
      final tracks = soundtracks();
      music.addPlaylistTracks('Imported', [tracks.last]);
      await tester.pumpWidget(
        host(
          const MusicCollectionPage(
            localPlaylistName: 'Imported',
            initialTitle: 'Imported',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final second = find.text('Soundtrack B');
      await tester.ensureVisible(second);
      await tester.tap(second);
      await tester.pump();
      expect(music.queue.map((track) => track.id), [
        'soundtrackA',
        'soundtrackB',
      ]);
      expect(music.current?.id, 'soundtrackB');
      expect(music.index, 1);
      final shuffle = find.text('Shuffle');
      await tester.ensureVisible(shuffle);
      await tester.tap(shuffle);
      await tester.pump();
      expect(music.shuffle, isTrue);
      expect(
        music.queue.map((track) => track.id),
        unorderedEquals(['soundtrackA', 'soundtrackB']),
      );
      await music.stop();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: _widgetTimeout,
  );

  testWidgets(
    'duplicating an imported playlist preserves unavailable occurrences but not favorite state',
    (tester) async {
      await prepareWidget(tester);
      music.playlistDetails.toggleFavorite('Imported');
      await tester.pumpWidget(
        host(
          const MusicCollectionPage(
            localPlaylistName: 'Imported',
            initialTitle: 'Imported',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Playlist options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duplicate playlist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Another');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final original = music.playlists['Imported']!;
      final copy = music.playlists['Another']!;
      expect(copy.map((track) => track.id), original.map((track) => track.id));
      expect(copy.map((track) => track.isYouTube), [false, true, false]);
      expect(music.playlistDetails.isFavorite('Another'), isFalse);
      music.removePlaylistTrack('Another', 1);
      expect(original[1].isYouTube, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: _widgetTimeout,
  );

  testWidgets(
    'legacy metadata stays unavailable until explicitly confirmed, then updates every occurrence',
    (tester) async {
      await prepareWidget(tester);
      await tester.pumpWidget(
        host(
          const MusicCollectionPage(
            localPlaylistName: 'Imported',
            initialTitle: 'Imported',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unavailable'), findsWidgets);
      await tester.tap(find.text('Earlier recording').first);
      await tester.pumpAndSettle();
      expect(requests.first.queryParameters['q'], 'Earlier recording Studio');
      expect(music.queue, isEmpty);
      await tester.tap(find.text('New recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(music.history.single.isYouTube, isFalse);
      expect(music.favorites.single.isYouTube, isFalse);
      await tester.tap(find.text('New recording'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace song'));
      await tester.pumpAndSettle();
      expect(music.favorites.single.id, 'soundtrackB');
      expect(music.history.single.id, 'soundtrackB');
      expect(music.playlists['Imported']!.map((track) => track.id), [
        'soundtrackB',
        'soundtrackA',
        'soundtrackB',
      ]);
      expect(music.queue, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: _widgetTimeout,
  );

  testWidgets(
    'URL import previews without a search or auto-save; sharing parameters stay local',
    (tester) async {
      await prepareWidget(tester);
      await tester.pumpWidget(host(const Scaffold(body: MusicPlaylistTools())));
      await tester.tap(find.text('Import link'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'https://youtube.com.example.org/playlist?list=PLRoadTrip',
      );
      await tester.pump();
      expect(find.textContaining('Paste a YouTube link'), findsOneWidget);
      expect(requests, isEmpty);
      await tester.enterText(
        find.byType(TextField),
        'https://music.youtube.com/playlist?list=PLRoadTrip&si=tracking',
      );
      await tester.pump();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(requests.map((uri) => uri.pathSegments.last), [
        'playlists',
        'playlistItems',
        'videos',
      ]);
      expect(requests.first.queryParameters['id'], 'PLRoadTrip');
      expect(
        requests.every((uri) => !uri.queryParameters.containsKey('si')),
        isTrue,
      );
      expect(find.text('Road trip'), findsOneWidget);
      expect(find.textContaining('Channel'), findsOneWidget);
      expect(music.playlists.containsKey('Road trip'), isFalse);
      await tester.tap(find.byTooltip('Save a copy to Nova'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(music.playlists['Road trip']!.single.id, 'soundtrackB');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: _widgetTimeout,
  );
}
