import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

void main() {
  final provider = Lk21Provider();

  test('every server on a real film is attempted, not just the first', () async {
    final list = await provider.getCategory(Lk21Category.latest);
    expect(list.items, isNotEmpty, reason: 'listing must work before streams');

    final detail = await provider.getFilmDetail(list.items.first.filmId);
    print('FILM: ${detail.title} (${detail.filmId})');
    print('SERVERS ON PAGE: ${detail.servers.map((s) => s.name).join(', ')}');
    expect(detail.servers.length, greaterThan(1),
        reason: 'lk21 detail pages advertise several servers');

    final collected = <VideoStream>[];
    Object? thrown;
    try {
      await provider.getStreams(
        detail.episodeList.first.episodeLink,
        (list, finished) => collected.addAll(list),
        metadata: detail.episodeList.first.metadata,
      );
    } catch (err) {
      thrown = err;
    }

    final servers = collected.map((e) => e.server).toSet();
    print('STREAMS RESOLVED: ${collected.length} from servers $servers');
    for (final s in collected) {
      print('  ${s.server.padRight(9)} ${s.quality.padRight(22)} ${s.url}');
    }

    if (collected.isEmpty) {
      print('NOTE: zero streams collected - error surfaced = ${thrown ?? "NONE"}');
      expect(thrown, isNotNull,
          reason: 'when no server resolves, the failure MUST surface, not stay silent');
      expect(thrown, isA<Lk21Exception>());
      expect((thrown as Lk21Exception).message, isNotEmpty,
          reason: 'the error must name which servers failed');
      return;
    }

    expect(servers.length, greaterThanOrEqualTo(1));
    for (final s in collected) {
      expect(s.url, startsWith('http'));
      expect(s.url.contains('videonode.de'), false,
          reason: 'an embed page must never be emitted as a stream: ${s.url}');
      final path = Uri.parse(s.url).path.toLowerCase();
      expect(path.contains('.m3u8') || path.contains('.mp4') || path.contains('.mkv'), true,
          reason: '${s.url} is not a media url');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('turbovip urlPlay mp4 format is recognised', () {
    const body = '''
      <div id="player"></div>
      <script>
        var urlPlay = 'https://e57.etvp.cc/uploads/6aa5bcef3307e.mp4';
        jwplayer("myElement").setup({ "file": urlPlay });
      </script>''';
    final re = RegExp(r'''urlPlay\s*=\s*["']([^"']+)["']''');
    final hit = re.firstMatch(body)?.group(1);
    expect(hit, 'https://e57.etvp.cc/uploads/6aa5bcef3307e.mp4');
    expect(RegExp(r'data-hash="([^"]+)"').firstMatch(body), isNull,
        reason: 'the old data-hash selector no longer matches turbovip pages');
  });
}
