import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/downloads/downloads.dart';
import 'package:kumaanime/features/content/playback/bundled_captions.dart';
import 'package:kumaanime/features/content/playback/captions.dart';
import 'package:kumaanime/features/content/playback/engine.dart';
import 'package:kumaanime/features/content/playback/policy.dart';
import 'package:kumaanime/features/content/playback/selectors.dart';
import 'package:kumaanime/features/content/playback/session.dart';
import 'package:kumaanime/features/content/playback/viewport.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as kit;

ContentUnit _unit(int n, [ContentData fields = const {}]) =>
    ContentUnit.fromMap({
      'id': 'ep$n',
      'number': n,
      'provider': 'licensed',
      'season': 2,
      'playable': true,
      ...fields,
    });

final _series = ContentItem.fromMap({
  'id': 'licensed:serial',
  'kind': 'series',
  'collections': ['asian-drama'],
  'title': 'Serial',
  'provider': 'licensed',
  'playable': true,
});

class _Pages extends ContentRepository {
  final requests = <(int, int?)>[];
  final resolved = <String>[];
  final first = Completer<ContentUnits>();
  bool cancelled = false;

  @override
  Future<ContentUnits> units(
    String id, {
    int page = 1,
    int? season,
    Future<void>? abortTrigger,
  }) async {
    requests.add((page, season));
    unawaited(abortTrigger?.then((_) => cancelled = true));
    return switch (page) {
      2 => first.future,
      3 => ContentUnits(items: [_unit(1)], more: true),
      4 => ContentUnits(
        items: [
          _unit(2, {'playable': false}),
          _unit(3, {'release': '2099-01-01'}),
          _unit(4, {'provider': 'metadata'}),
          _unit(1, {'season': 3, 'id': 'other-season'}),
        ],
        more: true,
      ),
      5 => ContentUnits(items: [_unit(6), _unit(5), _unit(6)], more: false),
      _ => throw StateError('Unexpected page $page'),
    };
  }

  @override
  Future<ContentUnit> resolve(
    String id,
    String unitId, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async {
    resolved.add(unitId);
    return _unit(5, {
      'sources': [
        {
          'provider': 'licensed',
          'license': 'Public domain',
          'url': 'https://media.example.org/5.webm',
          'format': 'webm',
        },
      ],
    });
  }
}

class _EmptyDownloads extends Fake implements ContentDownloads {
  @override
  Future<ContentUnit?> local(String id, String unitId) async => null;
}

class _Decoder extends Fake implements CatalogEngine {
  @override
  final viewport = CatalogViewport();
  @override
  Duration get duration => snapshot.value.duration;
  @override
  final tracks = ValueNotifier(const kit.Tracks());
  @override
  final snapshot = ValueNotifier(const NovaPlaybackSnapshot());
  @override
  Stream<ContentFailure> get errors => const Stream.empty();
  @override
  Stream<List<String>> get embedded => const Stream.empty();
  @override
  bool get ready => true;
  @override
  int? get preferredHeight => 720;
  @override
  bool get allowBackground => false;
  @override
  Future<void> setSubtitleOffset(double offset) async {}
  final subtitles = <String?>[];
  @override
  Future<void> selectEmbedded(String? id) async => subtitles.add(id);
  final prepared = <String>[];
  @override
  Future<void> prepare(ContentSource source, NovaMediaSource media) async {
    prepared.add(media.url);
    throw const ContentFailure('region');
  }

  @override
  Future<void> unload() async {
    snapshot.value = const NovaPlaybackSnapshot();
  }

  @override
  Future<void> dispose() async {
    tracks.dispose();
    snapshot.dispose();
  }
}

void main() {
  CatalogSession session(_Pages api, _Decoder engine, {bool party = false}) {
    final first = _unit(1);
    return CatalogSession(
      item: _series,
      initial: first,
      episodes: [first],
      strings: lookupAppLocalizations(const Locale('id')),
      playbackEngine: engine,
      repository: api,
      downloads: _EmptyDownloads(),
      nextPage: 2,
      season: 2,
      publish: party ? (_, _) {} : null,
    )..loading = false;
  }

  testWidgets(
    'late episode pages continue after duplicates and blocked releases, in season order',
    (tester) async {
      final api = _Pages();
      addTearDown(api.close);
      final engine = _Decoder();
      final player = session(api, engine);
      addTearDown(player.dispose);
      final fetching = player.loadMoreEpisodes();
      await player.loadMoreEpisodes();
      expect(api.requests, [(2, 2)]);
      engine.snapshot.value = const NovaPlaybackSnapshot(
        isInitialized: true,
        duration: Duration(minutes: 1),
        position: Duration(minutes: 1),
        status: NovaPlaybackStatus.completed,
      );
      expect(player.controls.nextEpisode.value.visible, isFalse);
      api.first.complete(const ContentUnits(items: [], more: true));
      await fetching;
      expect(api.requests, [(2, 2), (3, 2), (4, 2), (5, 2)]);
      expect(player.units.map((u) => u.id), ['ep1', 'ep5', 'ep6']);
      expect(player.controls.nextEpisode.value.visible, isTrue);
      expect(player.hasMoreEpisodes, isFalse);
      await tester.pump(const Duration(seconds: 8));
      expect(api.resolved, ['ep5']);
      expect(engine.prepared, ['https://media.example.org/5.webm']);
      expect(player.failure, 'region');
      expect(player.canRetry, isFalse);
    },
  );

  testWidgets(
    'the episode sheet loads more in place and opens the selected season entry',
    (tester) async {
      final api = _Pages();
      addTearDown(api.close);
      final player = session(api, _Decoder());
      addTearDown(player.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => player.showMenu(context, PlayerMenu.episodes),
                child: Text(player.strings.pcEpisodes),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(player.strings.pcEpisodes));
      await tester.pumpAndSettle();
      await tester.tap(find.text(player.strings.cbMore));
      api.first.complete(ContentUnits(items: [_unit(5)], more: false));
      await tester.pumpAndSettle();
      expect(find.text(player.strings.cbMore), findsNothing);
      final label =
          '${player.strings.cbSeasonNumber(2)} · ${player.strings.dcEpisodeNumber(5)}';
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(label), findsNothing);
      expect(player.unit.id, 'ep5');
      expect(player.index, 1);
      expect(api.resolved, ['ep5']);
      expect(player.failure, 'region');
    },
  );

  testWidgets(
    'disposing a paged session discards late responses, and party sessions do not page',
    (tester) async {
      final api = _Pages();
      addTearDown(api.close);
      final party = session(api, _Decoder(), party: true);
      await party.loadMoreEpisodes();
      expect(api.requests, isEmpty);
      party.dispose();
      final player = session(api, _Decoder());
      final pending = player.loadMoreEpisodes();
      player.dispose();
      api.first.complete(ContentUnits(items: [_unit(2)], more: true));
      await pending;
      expect(api.cancelled, isTrue);
      expect(player.units.map((u) => u.id), ['ep1']);
      expect(api.requests, [(2, 2)]);
    },
  );

  testWidgets(
    'a late Indonesian track supersedes the automatic fallback even with an undefined language tag',
    (tester) async {
      final api = _Pages();
      addTearDown(api.close);
      final engine = _Decoder();
      final player = session(api, engine);
      addTearDown(player.dispose);
      const english = kit.SubtitleTrack('1', 'English', 'en');
      engine.tracks.value = const kit.Tracks(subtitle: [english]);
       player.captions.configure(
         ContentSource.fromMap({}),
         offline: false,
         unitId: player.unit.id,
       );
      await tester.pump();
      expect(engine.subtitles.last, '1');
      engine.tracks.value = const kit.Tracks(
        subtitle: [english, kit.SubtitleTrack('2', 'Bahasa Indonesia', 'und')],
      );
      await tester.pump();
      expect(engine.subtitles.last, '2');
    },
  );

  testWidgets('Indonesian intertitles follow seeks and stay tied to the licensed cut', (tester) async {
    const item = 'commonsdrama:33151090';
    const duration = Duration(milliseconds: 1324160);
    final engine = _Decoder();
    addTearDown(engine.dispose);
    final captions = CatalogCaptions(engine, lookupAppLocalizations(const Locale('id')), item, 'guest');
    addTearDown(captions.dispose);
    final source = ContentSource.fromMap({
      'provider': 'commonsdrama',
      'license': 'Wikimedia Commons · Public domain',
      'url': 'https://upload.wikimedia.org/wikipedia/commons/1/14/Laborer%27s_Love_%281922%29.webm',
      'format': 'webm',
    });
    void seek(int seconds) => engine.snapshot.value = NovaPlaybackSnapshot(
      duration: duration,
      position: Duration(seconds: seconds),
    );
    seek(0);
    captions.configure(source, offline: false, unitId: 'film');
    await tester.pump();
    expect(captions.current.value.single.dialogue, contains('Cheng'));
    seek(357);
    expect(captions.current.value.single.dialogue, contains('kacamataku'));
    seek(360);
    expect(captions.current.value, isEmpty);
    seek(139);
    expect(captions.current.value.single.dialogue, contains('Dokter'));
    await captions.select(captions.tracks.first, remember: false);
    seek(357);
    expect(captions.current.value, isEmpty);
    captions.configure(source, offline: false, unitId: '6');
    expect(captions.tracks.where((track) => !track.isOff), isEmpty);
    expect(indonesianIntertitles('commonsdrama:157394252', 'film', duration), isNull);
    expect(indonesianIntertitles('tvmaze:33151090', 'film', duration), isNull);
    final boy = CaptionIndex(indonesianIntertitles('commonsdrama:157394252', 'film', const Duration(seconds: 816))!);
    expect(boy.at(const Duration(seconds: 102)).single.dialogue, contains('siput'));
    expect(boy.at(const Duration(seconds: 812)).single.dialogue, contains('Tamat'));
  });
  test('episode grants never come from catalog credits, blocked sources, or another edition', () {
    final metadata = ContentItem.fromMap({..._series.data, 'playable': false});
    final source = {
      'provider': 'licensed',
      'license': 'Public domain',
      'url': 'https://media.example.org/1.webm',
      'format': 'webm',
    };
    ContentUnit episode(ContentData fields) => _unit(1, {
      'license': 'Catalog credit',
      'sources': [fields],
    });
    expect(playableEpisode(metadata, episode(source)), isFalse);
    expect(
      playableEpisode(_series, episode({...source, 'license': ''})),
      isFalse,
    );
    expect(
      playableEpisode(_series, episode({...source, 'provider': 'other'})),
      isFalse,
    );
    expect(
      playableEpisode(_series, episode({...source, 'drm': true})),
      isFalse,
    );
    expect(playableEpisode(_series, episode(source)), isTrue);
  });
}
