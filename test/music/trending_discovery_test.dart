import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';

MusicTrack _song(
  int number,
  String title, {
  String artist = 'Band',
  String language = '',
  String description = '',
  int seconds = 192,
  bool official = false,
  bool childDirected = false,
  DateTime? published,
}) => MusicTrack.youtube(
  videoId: number.toString().padLeft(11, '0'),
  title: title,
  artist: artist,
  language: language,
  description: description,
  seconds: seconds,
  official: official,
  madeForKids: childDirected,
  publishedAt: published,
)!;

void main() {
  test('genre metadata, channel, duration and title exclusions beat official promotion', () {
    final excluded = [
      _song(1, 'Dangdut Pop (Official Audio)', official: true),
      _song(2, 'Remix KOPLO'),
      _song(3, 'Live Session', artist: 'Koplo Nusantara'),
      _song(4, 'Live session', description: 'Genre: Dangdut\n#IndonesianPop'),
      _song(5, 'Session', description: 'Terima kasih #KoploRemix'),
      _song(6, 'DJ REMIX Full Bass'),
      _song(7, 'Karaoke Version'),
      _song(8, 'Piano cover', seconds: 70),
      _song(9, 'Folk Compilation', seconds: 960),
      _song(10, 'Studio Podcast'),
      _song(11, 'Music Video Reaction'),
      _song(12, 'Fan Re-upload'),
      _song(13, 'Wajib nonton!'),
      _song(14, 'Clip', seconds: 19),
      _song(15, 'Group', childDirected: true),
      _song(16, 'Trailer', official: true),
      _song(17, 'Lagu K O P L O'),
    ];
    final legitimate = [
      _song(
        21,
        'Chain reaction (Official Audio)',
        artist: 'Group A',
        official: true,
      ),
      _song(22, 'Official acoustic cover', artist: 'Group B', official: true),
      _song(23, 'Daylight (Official Remix)', artist: 'DJ Ara', official: true),
      _song(
        24,
        'City Lights',
        artist: 'Studio - Topic',
        description:
            'Thank you for the reaction videos.\nMore: karaoke on Saturday.',
      ),
    ];
    expect(
      MusicTrendingService.curate([...excluded, ...legitimate]),
      unorderedEquals(legitimate),
    );
  });

  test('distinguishes Indonesian and international pop without treating all local songs as pop', () {
    final indonesia = _song(
      1,
      'New single',
      language: 'id-ID',
      description: '#Pop #Indie',
    );
    final pop = _song(
      2,
      'New single',
      description: 'Genre: Pop',
      language: 'en',
    );
    final unknown = _song(3, 'New single', language: 'id');
    final korean = _song(4, 'K-Pop Official Music Video');
    final anime = _song(5, 'アニメ soundtrack', description: '#JPop');
    expect(
      MusicTrendingService.genres(indonesia),
      containsAll([MusicGenre.indonesianPop, MusicGenre.indonesianIndie]),
    );
    expect(MusicTrendingService.genres(pop), {MusicGenre.internationalPop});
    expect(MusicTrendingService.genres(unknown), isEmpty);
    expect(MusicTrendingService.genres(korean), {MusicGenre.kPop});
    expect(
      MusicTrendingService.genres(anime),
      containsAll([MusicGenre.anime, MusicGenre.soundtrack, MusicGenre.jPop]),
    );
  });

  test('prefers the official upload, preserves distinct scripts and spaces artists', () {
    final fan = _song(1, 'Band - Shore (lyrics)');
    final official = _song(
      2,
      'Shore (Official Audio)',
      artist: 'Band - Topic',
      official: true,
    );
    final second = _song(3, '海', artist: 'BandVEVO');
    final third = _song(4, '山');
    final other = _song(5, 'Shore', artist: 'Guest');
    final another = _song(6, 'Rain', artist: 'Guest Two');
    final output = MusicTrendingService.curate([
      fan,
      official,
      second,
      third,
      other,
      another,
      another,
    ], rules: const MusicTrendingRules(maxPerArtist: 2));
    expect(output, [official, other, another, second]);
    expect(
      MusicTrendingService.songKey(second),
      isNot(MusicTrendingService.songKey(third)),
    );
  });

  test(
    'regional order stays stable unless bounded editorial promotions apply',
    () {
      final now = DateTime.utc(2026, 7, 13);
      final first = _song(1, 'First', artist: 'A');
      final future = _song(
        2,
        'Future',
        artist: 'B',
        published: now.add(const Duration(days: 1)),
      );
      final recent = _song(
        3,
        'Recent',
        artist: 'C',
        published: now.subtract(const Duration(days: 2)),
      );
      final catalog = [first, future, recent];
      expect(MusicTrendingService.curate(catalog, now: now), [
        recent,
        first,
        future,
      ]);
      expect(
        MusicTrendingService.curate(
          catalog,
          now: now,
          rules: const MusicTrendingRules(recentLift: 0),
        ),
        catalog,
      );
      expect(
        MusicTrendingService.curate(
          catalog,
          now: now,
          affinity: (track) => track == future ? 9 : 0,
        ).first,
        future,
      );
      expect(catalog, [first, future, recent]);
    },
  );
}
