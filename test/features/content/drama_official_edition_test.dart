import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/features/content/models/content.dart';
import 'package:kumaanime/features/content/playback/official_edition.dart';

void main() {
  const title = 'https://www.netflix.com/title/81040344';
  ContentItem show([ContentData fields = const {}]) => ContentItem.fromMap({
    'provider': 'tvmaze',
    'id': 'tvmaze:43687',
    'kind': 'series',
    'title': '오징어 게임',
    'aliases': ['Squid Game'],
    'collections': ['asian-drama'],
    'playable': false,
    ...fields,
  });

  test('only normalized title links are offered, never redirects or player URLs', () async {
    final client = MockClient((_) => throw StateError('Unexpected lookup'));
    addTearDown(client.close);
    for (final link in [
      title,
      'https://v.qq.com/detail/v/vbb35hm6m6da1wc.html',
      'https://www.gmm-tv.com/contents/8Qex7',
      'https://wetv.vip/en/play/if9a67aohhr5cpj-My%20Lecturer%20My%20Husband',
    ]) {
      expect(approvedEditionUrl(link), isTrue, reason: link);
      expect(await officialEdition(show({'officialUrl': '$link?ref=123'}), client: client), link);
    }
    for (final link in [
      'https://www.netflix.com.evil.test/title/81040344',
      'https://evil.test@www.netflix.com/title/81040344',
      'http://www.netflix.com/title/81040344',
      'https://www.netflix.com/login?next=https://other.test',
      'https://www.netflix.com/watch/81040344',
      'https://www.netflix.com:8443/title/81040344',
      'https://www.iq.com/play/%2f%2fexample.test',
      'https://www.youtube.com/watch?v=video',
    ]) {
      expect(approvedEditionUrl(link), isFalse, reason: link);
      expect(await officialEdition(show({'officialUrl': link}), client: client), isNull);
    }
    expect(await officialEdition(show({'playable': true}), client: client), isNull);
    expect(await officialEdition(show({'provider': 'commonsdrama'}), client: client), isNull);
  });

  test('legacy catalog lookup verifies both identity and title before exposing a link', () async {
    Future<String?> lookup(ContentData fields) {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://api.tvmaze.com/shows/43687');
        expect(request.followRedirects, isFalse);
        return http.Response(jsonEncode({
          'id': 43687,
          'name': 'Squid Game',
          'officialSite': '$title?tracking=off',
          ...fields,
        }), 200);
      });
      addTearDown(client.close);
      return officialEdition(show(), client: client);
    }
    expect(await lookup({}), title);
    expect(await lookup({'name': 'Another show'}), isNull);
    expect(await lookup({'id': 1}), isNull);
    expect(await lookup({'summary': 'x' * 65536}), isNull);
    expect(await lookup({'officialSite': 'https://example.org/video.mp4'}), isNull);
  });

  testWidgets('leaving detail cancels an outstanding lookup without a stale action', (tester) async {
    final abort = Completer<void>();
    final pending = Completer<http.Response>();
    final client = MockClient((_) => pending.future);
    addTearDown(client.close);
    final result = officialEdition(show(), client: client, abortTrigger: abort.future);
    await tester.pump();
    abort.complete();
    await tester.pump();
    expect(await result, isNull);
    pending.complete(http.Response('Service unavailable', 503));
    await tester.pump();
  });
}
