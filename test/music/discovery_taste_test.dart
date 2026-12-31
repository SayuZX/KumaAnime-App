import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/features/music/services/daily_mixes.dart';
import 'package:kumaanime/features/music/services/music_taste.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';
import 'package:kumaanime/l10n/generated/app_localizations_en.dart';

import 'music_fixtures.dart';

void main() {
  late Box box;
  late MusicTaste taste;
  setUp(() async {
    box = await Hive.openBox('discovery_taste', bytes: Uint8List(0));
    taste = MusicTaste(box);
  });
  tearDown(() async {
    taste.dispose();
    await box.close();
  });

  test('older genre choices survive upgrades and reset does not clear saved collections', () async {
    final old = testVideo('history0001');
    await box.put('music.library.favorites', [old.toMap()]);
    await box.put('music.taste', {
      'favorites': ['rock', 'unknownFutureGenre', 'jPop'],
      'hidden': ['rock'],
      'dismissed': [old.id],
      'signals': {'malformed': 'ignored'},
    });
    final migrated = MusicTaste(box);
    addTearDown(migrated.dispose);
    final rock = testVideo('rocksong001', title: 'Rock Band');
    expect(migrated.isFavorite(MusicGenre.jPop), isTrue);
    expect(migrated.isFavorite(MusicGenre.rock), isFalse);
    expect(migrated.includes(old), isFalse);
    expect(migrated.includes(rock), isFalse);
    migrated.favoriteGenre(MusicGenre.rock, true);
    expect(migrated.includes(rock), isTrue);
    migrated.complete(rock);
    migrated.searched([rock]);
    final restored = MusicTaste(box);
    addTearDown(restored.dispose);
    expect(restored.affinity(rock), greaterThan(4));
    restored.clearHistory();
    expect(restored.affinity(rock), 4);
    expect(restored.includes(old), isFalse);
    restored.reset();
    final reset = MusicTaste(box);
    addTearDown(reset.dispose);
    expect(reset.useLibrary, isFalse);
    expect(reset.includes(old), isTrue);
    expect(reset.affinity(rock), 0);
    expect(box.get('music.library.favorites'), [old.toMap()]);
  });

  test('skips, completions, searches, genres and explicit feedback affect picks, not the library', () {
    final first = testVideo('firstsong01', artist: 'A');
    final second = testVideo('next_song02', artist: 'B');
    final chart = [first, second];
    MusicAffinity profile() =>
        MusicAffinity(taste: taste, history: [], favorites: [], playlists: []);
    expect(profile().recommend(chart), chart);
    taste.searched([second]);
    expect(profile().recommend(chart), [second, first]);
    taste.clearHistory();
    taste.complete(second);
    expect(profile().recommend(chart), [second, first]);
    taste.skip(first);
    taste.skip(first);
    expect(profile().recommend(chart), [second]);
    taste.notInterested(second);
    expect(profile().recommend(chart), isEmpty);
    taste.clearDismissals();
    expect(profile().recommend(chart), [second]);
    expect(chart, [first, second]);
    final child = MusicTrack.youtube(
      videoId: 'childsong01',
      title: 'Song',
      artist: 'A',
      madeForKids: true,
    )!;
    taste.complete(child);
    taste.searched([child]);
    expect(taste.signal(child), 0);
    expect(taste.affinity(child), 0);
  });

  test('local artist affinity applies only after enough distinct signals', () {
    final other = testVideo('othersong01', artist: 'Other');
    final followUp = testVideo('favorites01');
    final tracks = [other, followUp];
    final recent = testVideo('history0001');
    final liked = testVideo('favorited01');
    final saved = testVideo('playlist001');
    MusicAffinity profile(bool usePlaylists) => MusicAffinity(
      taste: taste,
      history: [recent],
      favorites: [liked],
      playlists: usePlaylists
          ? [
              [saved],
            ]
          : [],
    );
    expect(profile(false).recommend(tracks), tracks);
    expect(profile(true).recommend(tracks).first, followUp);
    taste.reset();
    expect(profile(true).recommend(tracks), tracks);
  });

  test('a completed recommendation raises its learned log odds, a skip lowers it, reset forgets it', () async {
    final song = testVideo('rankmodel01');
    final sample = MusicAffinity(
      taste: taste,
      history: [],
      favorites: [],
      playlists: [],
    ).listeningSample(song);
    final before = taste.score(sample);
    taste.complete(song, sample: sample);
    final restored = MusicTaste(box);
    addTearDown(restored.dispose);
    expect(restored.score(sample), greaterThan(before));
    restored.skip(song, sample: sample);
    expect(restored.score(sample), lessThan(before));
    restored.clearHistory();
    expect(restored.score(sample), before);
  });

  test('agreement beats an isolated lead and recent songs return only for sparse radios', () {
    final tracks = [
      for (var n = 0; n < 5; n++) testVideo('blend00000$n', artist: 'Band $n'),
    ];
    final [seed, lead, agreed, third, fourth] = tracks;
    final blended = MusicRecommendationEngine.blendRadio(
      [
        [lead, lead, agreed],
        [agreed, third],
        [fourth, agreed],
      ],
      [seed],
    );
    expect(blended.first, agreed);
    taste.listened(agreed);
    List<MusicTrack> radio(List<MusicTrack> items) =>
        MusicRecommendationEngine.queueRecommendations(
          current: seed,
          queue: [seed],
          related: items,
          taste: taste,
        );
    expect(radio(blended), unorderedEquals([lead, third, fourth]));
    expect(radio([agreed, lead]), contains(agreed));
  });

  test('artist plays are logarithmic and counted once across collections', () {
    final a = testVideo('artist00001', artist: 'Scope - Topic');
    final b = testVideo('artist00002', artist: 'ScopeVEVO');
    final c = testVideo('artist00003', artist: 'North');
    final next = testVideo('artist00004', artist: 'Scope');
    final profile = MusicAffinity(
      taste: taste,
      history: [a, b, c],
      favorites: [a],
      playlists: [
        [b, c],
      ],
      playCounts: {a.id: 2, b.id: 1, c.id: 15},
    );
    // log(1 + 2 + 1) / log(1 + 15) = 1/2.
    expect(profile.artistAffinity(next), closeTo(.5, 1e-10));
    expect(profile.artistAffinity(c), 1);
    expect(profile.artistAffinity(testVideo('unheard0001')), 0);
    taste.useLibraryForPicks(false);
    expect(profile.artistAffinity(next), 0);
  });

  test(
    'Speed Dial repeats keep gaining past eight, at diminishing returns',
    () {
      final recent = testVideo('dialtrack01', artist: 'East');
      final older = testVideo('dialtrack02', artist: 'West');
      List<MusicTrack> dial(int plays) =>
          MusicRecommendationEngine.buildSpeedDial(
            history: [recent, older],
            favorites: [],
            playCounts: {recent.id: plays, older.id: plays + 4},
            taste: taste,
          );
      expect(dial(8).first, older);
      expect(dial(100).first, recent);
      taste.complete(older);
      expect(dial(100).first, older);
      taste.skip(older);
      expect(dial(8).first, recent);
      taste.skip(older);
      expect(dial(8), [recent]);
    },
  );

  test('Speed Dial decays qualified plays and ignores short starts', () {
    final now = DateTime.utc(2026, 12, 31);
    final old = testVideo('qualified01', artist: 'Past');
    final newSong = testVideo('qualified02', artist: 'Present');
    final skipped = testVideo('qualified03', artist: 'Other');
    taste.listened(old, at: now.subtract(const Duration(days: 63)));
    taste.listened(old, at: now.subtract(const Duration(days: 42)));
    taste.listened(newSong, at: now);
    taste.skip(skipped);
    final restored = MusicTaste(box);
    addTearDown(restored.dispose);
    expect(restored.dialWeight(old, now)!.plays, closeTo(.375, 1e-10));
    final picks = MusicRecommendationEngine.buildSpeedDial(
      history: [skipped, newSong, old],
      favorites: [],
      playCounts: {skipped.id: 1, newSong.id: 1, old.id: 2},
      fallbackTrending: [skipped],
      taste: restored,
      now: now,
    );
    expect(picks, [newSong, old]);
    restored.clearHistory();
    expect(restored.dialWeight(old, now), isNull);
  });

  test('queue filters versions, spaces its boundary and prefers audio', () {
    final current = testVideo('queuepick01', title: 'Dawn', artist: 'A');
    final last = testVideo('queuepick02', title: 'Dusk', artist: 'B');
    final same = testVideo('queuepick03', title: 'Over', artist: 'B - Topic');
    final other = testVideo('queuepick04', title: 'Back', artist: 'A');
    final video = MusicTrack.youtube(
      videoId: 'queuepick05',
      title: 'Light (Official Music Video)',
      artist: 'C',
      isVideo: true,
    )!;
    final audio = testVideo(
      'queuepick06',
      title: 'Light (Official Audio)',
      artist: 'C',
    );
    final hidden = testVideo('queuepick07', title: 'Hush', artist: 'D');
    taste.notInterested(hidden);
    taste.hideGenre(MusicGenre.rock, true);
    final queue = [current, last];
    final related = [
      same,
      other,
      video,
      audio,
      hidden,
      testVideo(last.id, title: 'Changed metadata'),
      testVideo('queuepick08', title: 'Dawn (Slowed + Reverb)', artist: 'A'),
      testVideo('queuepick09', title: 'Dusk (Lyrics)', artist: 'BVEVO'),
      testVideo('queuepick10', title: 'Hush (Live)', artist: 'D'),
      testVideo('queuepick11', title: 'Rock'),
      testVideo('queuepick12', title: 'Free MP3'),
      MusicTrack.youtube(
        videoId: 'queuepick13',
        title: 'For children',
        artist: 'E',
        madeForKids: true,
      )!,
    ];
    final restored = MusicTaste(box);
    addTearDown(restored.dispose);
    final picks = MusicRecommendationEngine.queueRecommendations(
      current: current,
      queue: queue,
      related: related,
      taste: restored,
    );
    expect(picks, [audio, other, same]);
    expect(queue, [current, last]);
    expect(related.first, same);
  });

  test('recommendations use artist plays, likes and new skip feedback', () {
    final current = testVideo('tastepick01', artist: 'Seed');
    final prior = testVideo('tastepick02', artist: 'North');
    final frequent = testVideo('tastepick03', artist: 'South');
    final fresh = testVideo('tastepick04', artist: 'South - Topic');
    final liked = testVideo('tastepick05', artist: 'West');
    final neutral = testVideo('tastepick06', artist: 'East');
    List<MusicTrack> picks() => MusicRecommendationEngine.queueRecommendations(
      current: current,
      queue: [current],
      related: [neutral, fresh, liked],
      history: [prior, frequent, current],
      favorites: [liked],
      playCounts: {frequent.id: 100},
      taste: taste,
    );
    expect(picks(), [liked, fresh, neutral]);
    taste.skip(liked);
    expect(picks(), [fresh, neutral, liked]);
    taste.skip(liked);
    expect(picks(), [fresh, neutral]);
  });

  test('explicit genres still rank eligible songs after library opt-out', () {
    final rock = testVideo('tastegenre1', artist: 'Rock');
    final other = testVideo('tastegenre2', artist: 'Other');
    taste.useLibraryForPicks(false);
    taste.favoriteGenre(MusicGenre.rock, true);
    final profile = MusicAffinity(
      taste: taste,
      history: [other],
      favorites: [other],
      playlists: [],
      playCounts: {other.id: 80},
    );
    expect(profile.recommend([other, rock]), [rock, other]);
    taste.hideGenre(MusicGenre.rock, true);
    expect(profile.recommend([other, rock]), [other]);
  });

  test(
    'session choices promote the artist but tire of the exact recording',
    () {
      final completed = testVideo('session0001', artist: 'East');
      final skipped = testVideo('session0002', artist: 'West');
      final moreEast = testVideo('session0003', artist: 'East');
      final moreWest = testVideo('session0004', artist: 'West');
      final neutral = testVideo('session0005', artist: 'South');
      List<MusicTrack> picks() =>
          MusicRecommendationEngine.queueRecommendations(
            current: testVideo('session0006'),
            queue: [],
            related: [neutral, moreEast, moreWest],
            taste: taste,
          );
      taste.complete(completed);
      taste.skip(skipped);
      expect(taste.sessionAffinity(completed), lessThan(0));
      expect(taste.sessionAffinity(moreWest), lessThan(0));
      expect(picks(), [moreEast, neutral, moreWest]);
      taste.clearHistory();
      expect(picks(), [neutral, moreEast, moreWest]);
    },
  );

  test(
    'library opt-out ignores favorites, repeats and stale listener data',
    () {
      final song = testVideo('private0001', artist: 'Private');
      final fallback = testVideo('public00001');
      final child = MusicTrack.youtube(
        videoId: 'private0002',
        title: 'Kids',
        artist: song.artist,
        madeForKids: true,
      )!;
      taste.complete(child);
      expect(taste.sessionAffinity(song), 0);
      taste.favoriteGenre(MusicGenre.rock, true);
      taste.complete(song);
      taste.listened(song);
      taste.useLibraryForPicks(false);
      taste.complete(song);
      taste.listened(song);
      taste.searched([song]);
      final restored = MusicTaste(box);
      addTearDown(restored.dispose);
      expect(restored.isFavorite(MusicGenre.rock), isTrue);
      expect(restored.signal(song), 0);
      expect(taste.sessionAffinity(song), 0);
      expect(
        MusicRecommendationEngine.buildSpeedDial(
          history: [song],
          favorites: [song],
          playCounts: {song.id: 100},
          fallbackTrending: [fallback],
          taste: restored,
        ),
        [fallback],
      );
      expect(
        MusicRecommendationEngine.queueRecommendations(
          current: testVideo('public00002', artist: 'Seed'),
          queue: [],
          related: [fallback, song],
          history: [song],
          favorites: [song],
          playCounts: {song.id: 100},
          taste: restored,
        ),
        [fallback, song],
      );
      restored.useLibraryForPicks(true);
      expect(restored.affinity(song), 0);
      expect(restored.dialWeight(song, DateTime.now()), isNull);
    },
  );

  test(
    'feedback evicts the oldest ID but never persists session artists',
    () async {
      MusicTrack song(int i) => testVideo(i.toString().padLeft(11, '0'));
      await box.put('music.taste', {
        'signals': {for (var i = 0; i < 300; i++) song(i).id: 1},
        'listens': {
          for (var i = 0; i < 300; i++) song(i).id: [1234, 1.0],
        },
      });
      final active = MusicTaste(box);
      addTearDown(active.dispose);
      active.complete(song(0));
      active.skip(song(300));
      final now = DateTime.utc(2026, 12, 31);
      active.listened(song(300), at: now);
      final restored = MusicTaste(box);
      addTearDown(restored.dispose);
      expect(restored.signal(song(0)), 2);
      expect(restored.signal(song(1)), 0);
      expect(restored.signal(song(300)), -1);
      expect(restored.dialWeight(song(0), now), isNull);
      expect(restored.dialWeight(song(300), now)!.plays, 1);
      expect(restored.sessionAffinity(song(301)), 0);
      expect(box.get('music.taste').toString(), isNot(contains('Studio')));
    },
  );

  test('mixes use real library events, keep weekly picks unseen and retain the exact day order', () {
    final songs = [
      for (var i = 0; i < 12; i++)
        testVideo(
          i.toString().padLeft(11, '0'),
          title: 'Song $i',
          artist: 'Studio ${i % 4}',
        ),
    ];
    final saved = testVideo('track_added').addedNow();
    final hidden = testVideo('hidden00001', title: 'Koplo remix');
    Map<String, List<MusicTrack>> mixes(DateTime day) => {
      for (final mix in DailyMixes.smart(
        loc: AppLocalizationsEn(),
        history: songs.take(7).toList(),
        favorites: [songs.first, songs[2]],
        playlists: [
          [saved, songs.first],
        ],
        playCounts: {
          for (final (i, song) in songs.take(7).indexed) song.id: i + 2,
        },
        trending: [songs.first, ...songs.skip(7), hidden],
        taste: taste,
        day: day,
      ))
        mix.id: mix.tracks,
    };
    final monday = DateTime(2026, 6, 1);
    final albums = mixes(monday);
    expect(
      albums.keys,
      containsAll([
        'mix:liked',
        'mix:most',
        'mix:recent',
        'mix:repeat',
        'mix:weekly',
        'mix:day',
        'mix:artists',
        'mix:added',
        'mix:indonesia',
        'mix:top',
      ]),
    );
    expect(albums['mix:most']!.first, songs[6]);
    expect(albums['mix:added'], [saved]);
    expect(albums['mix:weekly'], unorderedEquals(songs.skip(7)));
    expect(
      albums['mix:weekly'],
      mixes(monday.add(const Duration(days: 5)))['mix:weekly'],
    );
    expect(albums['mix:day'], mixes(monday)['mix:day']);
    expect(albums.values.expand((items) => items), isNot(contains(hidden)));
    expect(
      albums['mix:day']!.map((t) => t.id).toSet(),
      hasLength(albums['mix:day']!.length),
    );
  });
}
