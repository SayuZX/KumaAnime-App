import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

void main() {
  final provider = Lk21Provider();

  test('no duplicate server resolves; each server tried exactly once', () async {
    final list = await provider.getCategory(Lk21Category.latest);
    final detail = await provider.getFilmDetail(list.items.first.filmId);
    print('SERVERS: ${detail.servers.map((s) => s.name).join(', ')}');
    print('EMBEDS : ${detail.embedUrls.length}');

    final collected = <VideoStream>[];
    Object? thrown;
    try {
      await provider.getStreams(
        detail.episodeList.first.episodeLink,
        (l, f) => collected.addAll(l),
        metadata: detail.episodeList.first.metadata,
      );
    } catch (e) {
      thrown = e;
    }
    if (thrown is Lk21Exception) {
      final parts = thrown.message.split(' | ');
      print('ATTEMPTS REPORTED: ${parts.length} -> ${parts.join(' / ')}');
      final names = parts.map((e) => e.split(':').first.trim()).toList();
      expect(names.toSet().length, names.length,
          reason: 'each server must be attempted once, no duplicates: $names');
      expect(names.length, detail.servers.length,
          reason: 'every advertised server must be attempted');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('single-server metadata narrows to exactly that server', () async {
    final list = await provider.getCategory(Lk21Category.latest);
    final detail = await provider.getFilmDetail(list.items.first.filmId);
    final target = detail.servers.firstWhere((s) => s.name == 'hydrax',
        orElse: () => detail.servers.last);
    final meta = provider.streamMetadataFor(detail, only: target);
    print('NARROWED META for ${target.name}: $meta');
    expect(meta.contains(target.url), true);
    for (final other in detail.servers.where((s) => s.url != target.url)) {
      expect(meta.contains(other.url), false,
          reason: 'metadata must not leak ${other.name}');
    }
    expect(meta.contains('"embeds":[]'), true,
        reason: 'embeds must be empty so only the chosen server is resolved');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
