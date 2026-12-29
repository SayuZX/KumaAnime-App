import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/commons/titleNormalizer.dart';

void main() {
  group('TitleNormalizer.normalize', () {
    test('strips episode numbers and resolution tags', () {
      expect(
        TitleNormalizer.normalize('LV999 no Murabito Episode 5 [1080p]'),
        'LV999 no Murabito',
      );
    });
    test('strips fansub tags and brackets', () {
      expect(
        TitleNormalizer.normalize('[SubsPlease] Solo Leveling - 03 (720p)'),
        'Solo Leveling',
      );
    });
    test('strips season labels only when stripSeason is true', () {
      expect(
        TitleNormalizer.normalize('Spy x Family Season 2 (TV)', stripSeason: true),
        'Spy x Family',
      );
      expect(
        TitleNormalizer.normalize('Spy x Family Season 2 (TV)', stripSeason: false),
        'Spy x Family Season 2',
      );
    });
    test('keeps unicode/japanese intact', () {
      expect(TitleNormalizer.normalize('LV999の村人'), 'LV999の村人');
    });
    test('collapses extra punctuation and whitespace', () {
      expect(TitleNormalizer.normalize('Naruto:  Shippuuden!!'),
          'Naruto Shippuuden');
    });
  });

  group('TitleNormalizer.candidateTitles', () {
    test('orders romaji, english, native, synonyms; dedupes; drops nulls', () {
      final titles = TitleNormalizer.candidateTitles(
        title: {
          'romaji': 'LV999 no Murabito',
          'english': 'LV999 Village',
          'native': 'LV999の村人',
        },
        synonyms: ['Murabito desu ga, nani ka?', null, 'LV999 no Murabito'],
        fallback: 'LV9990村人',
      );
      expect(titles, [
        'LV999 no Murabito',
        'LV999 Village',
        'LV999の村人',
        'Murabito desu ga nani ka',
        'LV9990村人',
      ]);
    });
    test('preserves season in candidate titles', () {
      final titles = TitleNormalizer.candidateTitles(
        title: {
          'romaji': 'Spy x Family Season 2',
          'english': 'Spy x Family Season 2',
        },
      );
      expect(titles.first, 'Spy x Family Season 2');
    });
  });

  group('TitleNormalizer.similarity', () {
    test('identical strings score 1', () {
      expect(TitleNormalizer.similarity('Naruto', 'naruto'), 1.0);
    });
    test('different seasons return 0', () {
      expect(
        TitleNormalizer.similarity('Spy x Family Season 2', 'Spy x Family Season 1'),
        0.0,
      );
      expect(
        TitleNormalizer.similarity('Jujutsu Kaisen S2', 'Jujutsu Kaisen S1'),
        0.0,
      );
    });
    test('season 2 vs unversioned season 1 is penalized', () {
      final s = TitleNormalizer.similarity('Spy x Family Season 2', 'Spy x Family');
      expect(s, lessThanOrEqualTo(0.5));
    });
    test('movie vs series is penalized', () {
      final s = TitleNormalizer.similarity('Kimetsu no Yaiba Movie', 'Kimetsu no Yaiba');
      expect(s, lessThanOrEqualTo(0.3));
    });
    test('unrelated strings score low', () {
      expect(TitleNormalizer.similarity('Naruto', 'Bleach'), lessThan(0.3));
    });
  });
}
