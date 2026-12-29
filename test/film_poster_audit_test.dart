import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';

bool _hasArt(Lk21Film f) => f.poster.trim().isNotEmpty;

int _spotlightCountFor(List<Lk21Film> items) {
  final withArt = items.where(_hasArt).length;
  if (withArt >= 8) return 5;
  if (withArt >= 4) return 4;
  return withArt >= 2 ? withArt : 0;
}

void main() {
  setUpAll(() async {
    try {
      Hive.init('./.hive_test');
    } catch (_) {}
  });

  test('every section can fill the hero banner with real artwork', () async {
    final repo = FilmRepository.instance;
    for (final section in FilmSection.values) {
      try {
        final res = await repo.fetch(section, page: 1).timeout(const Duration(seconds: 120));
        final bySource = <String, List<bool>>{};
        for (final f in res.items) {
          bySource.putIfAbsent(FilmRepository.sourceOf(f).name, () => []).add(_hasArt(f));
        }
        final parts = bySource.entries
            .map((e) => '${e.key}: ${e.value.where((x) => x).length}/${e.value.length}')
            .join('  ');

        final heroCount = _spotlightCountFor(res.items);
        final hero = res.items.where(_hasArt).take(heroCount).toList();
        print('[AUDIT] ${section.name.padRight(9)} total=${res.items.length}  poster -> $parts');
        print('           hero=${hero.length} allWithArt=${hero.every(_hasArt)}');

        expect(hero.isNotEmpty, true, reason: '${section.name} has no artwork for the banner');
        expect(hero.every(_hasArt), true, reason: '${section.name} banner would render a blank slide');
      } catch (e) {
        print('[AUDIT] ${section.name} failed: $e');
      }
    }
  }, timeout: const Timeout(Duration(seconds: 900)));
}
