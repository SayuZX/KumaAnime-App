import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/commons/titleNormalizer.dart';

double best(String query, List<String> names) {
  double top = 0;
  for (final n in names) {
    final s = TitleNormalizer.similarity(query, n);
    if (s > top) top = s;
  }
  return top;
}

void main() {
  const threshold = 0.55;

  group('source-result matching guards wrong-anime binding', () {
    test('a near-identical title clears the confidence bar', () {
      final score = TitleNormalizer.similarity(
        'Solo Leveling',
        'Solo Leveling',
      );
      expect(score, greaterThanOrEqualTo(threshold));
    });

    test('season 2 query does not bind to the season 1 root', () {
      final score = TitleNormalizer.similarity(
        'Spy x Family Season 2',
        'Spy x Family',
      );
      expect(score, lessThan(threshold));
    });

    test('a movie query does not bind to the TV series of the same name', () {
      final score = TitleNormalizer.similarity(
        'Jujutsu Kaisen 0 Movie',
        'Jujutsu Kaisen',
      );
      expect(score, lessThan(threshold));
    });

    test('an unrelated show that merely shares a word is rejected', () {
      final score = TitleNormalizer.similarity(
        'Attack on Titan',
        'Attack No. 1',
      );
      expect(score, lessThan(threshold));
    });

    test('fansub noise around the right title still matches', () {
      final score = TitleNormalizer.similarity(
        'Solo Leveling',
        '[SubsPlease] Solo Leveling - 03 (720p)',
      );
      expect(score, greaterThanOrEqualTo(threshold));
    });

    test('best-of picks the correct season among mixed results', () {
      final results = [
        'Spy x Family',
        'Spy x Family Season 2',
        'Spy x Family Movie: Code White',
      ];
      expect(best('Spy x Family Season 2', results),
          greaterThanOrEqualTo(threshold));
      expect(
        TitleNormalizer.similarity('Spy x Family Season 2', 'Spy x Family Movie: Code White'),
        lessThan(threshold),
      );
    });

    test('when nothing clears the bar the whole set is below threshold', () {
      final results = ['One Piece', 'One Punch Man', 'Onepunch spinoff'];
      expect(best('Bleach: Thousand-Year Blood War', results),
          lessThan(threshold));
    });
  });
}
