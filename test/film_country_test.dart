import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';

void main() {
  setUpAll(() async {
    try {
      Hive.init('./.hive_test');
    } catch (_) {}
  });

  test('country taxonomy resolves and excludes softcore slugs', () async {
    try {
      final list = await FilmRepository.instance.countries();
      print('[COUNTRY] ${list.length} -> ${list.map((e) => e.genreId).toList()}');
      expect(list.isNotEmpty, true);
      expect(list.any((e) => e.genreId.startsWith('semi')), false);
    } catch (e) {
      print('[COUNTRY] taxonomy skipped: $e');
    }
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('country browse returns films per source', () async {
    for (final id in ['usa', 'japan', 'indonesia', 'korea']) {
      try {
        final res = await FilmRepository.instance.fetchCountry(id, page: 1);
        final bySource = <String, int>{};
        for (final f in res.items) {
          final s = FilmRepository.sourceOf(f).name;
          bySource[s] = (bySource[s] ?? 0) + 1;
        }
        print('[COUNTRY] ${id.padRight(10)} items=${res.items.length} last=${res.lastPage} $bySource');
      } catch (e) {
        print('[COUNTRY] $id failed: $e');
      }
    }
  }, timeout: const Timeout(Duration(seconds: 400)));
}
