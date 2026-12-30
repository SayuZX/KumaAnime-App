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
