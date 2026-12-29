import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/models/subtitle.dart';
import 'package:kumaanime/services/subtitleLabels.dart';

SubtitleTrack track(String language, {String? note, int? episode}) =>
    SubtitleTrack(
      language: language,
      url: 'subsource:${language.hashCode}-${note.hashCode}-$episode',
      format: 'zip',
      source: 'SubSource',
      note: note,
      episode: episode,
    );

void main() {
  group('languageName', () {
    test('maps SubSource english names to Bahasa labels', () {
      expect(SubtitleLabels.languageName('indonesian'), 'Bahasa Indonesia');
      expect(SubtitleLabels.languageName('Indonesian'), 'Bahasa Indonesia');
      expect(SubtitleLabels.languageName('english'), 'Bahasa Inggris');
      expect(SubtitleLabels.languageName('japanese'), 'Bahasa Jepang');
      expect(SubtitleLabels.languageName('brazillian portuguese'),
          'Bahasa Portugis (Brasil)');
      expect(SubtitleLabels.languageName('brazilian portuguese'),
          'Bahasa Portugis (Brasil)');
    });

    test('maps legacy Indonesian short names too', () {
      expect(SubtitleLabels.languageName('Indonesia'), 'Bahasa Indonesia');
      expect(SubtitleLabels.languageName('Inggris'), 'Bahasa Inggris');
      expect(SubtitleLabels.languageName('Jepang'), 'Bahasa Jepang');
      expect(SubtitleLabels.languageName('id'), 'Bahasa Indonesia');
    });

    test('unknown languages are capitalized as-is', () {
      expect(SubtitleLabels.languageName('cebuano'), 'Cebuano');
      expect(SubtitleLabels.languageName(''), '');
      expect(SubtitleLabels.languageName('Subtitle Bawaan'), 'Subtitle Bawaan');
    });
  });

  group('noise tokens', () {
    test('resolutions, codecs, platforms and years are noise', () {
      for (final t in [
        '1080p', '720P', '4K', '2160p', 'x265', 'H.264', 'HEVC',
        'WEB-DL', 'WEBRip', 'BluRay', 'NF', 'AMZN', 'AAC', 'DDP5.1',
        '2024', 'S01E05', 'EP12', 'E05',
      ]) {
        expect(SubtitleLabels.isNoiseToken(t), isTrue, reason: t);
      }
    });

    test('real release groups are not noise', () {
      for (final t in ['DDM', 'Alas.Roban', 'SubsPlease', 'Erai-raws']) {
        expect(SubtitleLabels.isNoiseToken(t), isFalse, reason: t);
      }
    });

    test('cleanGroupTag rejects long, numeric and noise tags', () {
      expect(SubtitleLabels.cleanGroupTag('DDM'), 'DDM');
      expect(SubtitleLabels.cleanGroupTag('  Pahe '), 'Pahe');
      expect(SubtitleLabels.cleanGroupTag('1080p'), isNull);
      expect(SubtitleLabels.cleanGroupTag('123456'), isNull);
      expect(SubtitleLabels.cleanGroupTag('AVeryLongReleaseGroupName'), isNull);
      expect(SubtitleLabels.cleanGroupTag(null), isNull);
      expect(SubtitleLabels.cleanGroupTag(''), isNull);
    });
  });

  group('buildLabels', () {
    test('single language shows just the language, no group tag', () {
      final labels = SubtitleLabels.buildLabels([
        track('indonesian', note: 'Alas Roban'),
        track('english', note: 'DDM'),
      ]);
      expect(labels, ['Bahasa Indonesia', 'Bahasa Inggris']);
    });

    test('duplicates get the clean short group tag', () {
      final labels = SubtitleLabels.buildLabels([
        track('indonesian', note: 'DDM'),
        track('indonesian', note: 'Pahe'),
        track('english'),
      ]);
      expect(labels,
          ['Bahasa Indonesia · DDM', 'Bahasa Indonesia · Pahe', 'Bahasa Inggris']);
    });

    test('duplicates without usable tags fall back to numbering', () {
      final labels = SubtitleLabels.buildLabels([
        track('indonesian'),
        track('indonesian', note: '1080p'),
        track('indonesian'),
      ]);
      expect(labels,
          ['Bahasa Indonesia', 'Bahasa Indonesia 2', 'Bahasa Indonesia 3']);
    });

    test('anime episode is appended when known', () {
      final labels = SubtitleLabels.buildLabels(
        [
          track('indonesian', episode: 5),
          track('english'),
        ],
        episodeNumber: 5,
      );
      expect(labels, ['Bahasa Indonesia · Ep 5', 'Bahasa Inggris']);
    });

    test('film mode (episodeNumber 0) never appends Ep', () {
      final labels = SubtitleLabels.buildLabels(
        [track('indonesian', episode: 5)],
      );
      expect(labels, ['Bahasa Indonesia']);
    });

    test('legacy and SubSource spellings of one language deduplicate together', () {
      final labels = SubtitleLabels.buildLabels([
        track('Indonesia', note: 'DDM'),
        track('indonesian', note: 'Pahe'),
      ]);
      expect(labels,
          ['Bahasa Indonesia · DDM', 'Bahasa Indonesia · Pahe']);
    });
  });
}
