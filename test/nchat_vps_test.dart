import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/monetization/novaFunctions.dart';

void main() {
  test('member API keeps the configured HTTPS reverse proxy prefix', () {
    for (final name in [
      'data',
      'live',
      'friendshipChange',
      'friendshipDiscover',
      'avatarDecorationApply',
      'contentRequestComment',
      'nchatSpace',
      'nchatMessage',
      'nchatBoard',
      'nchatGuild',
      'nchatClan',
      'nchatSearch',
      'nchatSecurity',
      'nchatStanding',
      'registration',
      'media',
      'nchatCallRoom',
      'socialProfile',
      'novaLeaderboard',
      'novaProgression',
      'nchatLocation',
      'catalog',
      'novaContent',
      'worldSync',
      'worldPresence',
    ]) {
      for (final suffix in ['', '/']) {
        final endpoint = novaMemberEndpoint(
          name,
          baseUrl: 'https://nova.example:8443/v2/api$suffix',
        );
        expect(
          endpoint,
          Uri.parse('https://nova.example:8443/v2/api/nchat/v2/$name'),
        );
      }
    }
  });

  test('lost acknowledgements and server rejection never look like a send', () {
    for (final status in [200, 502, 429, 401, 403, 404]) {
      final code = switch (status) {
        200 => 'internal',
        429 => 'resource-exhausted',
        401 => 'unauthenticated',
        403 => 'permission-denied',
        404 => 'not-found',
        _ => 'unavailable',
      };
      expect(
        () => novaMemberResponse(http.Response('<html>', status)),
        throwsA(isA<NovaMemberException>().having((e) => e.code, 'code', code)),
      );
    }
    expect(
      () => novaMemberResponse(
        http.Response(
          '{"error":{"code":"already-exists","message":"duplicate_request","details":{"id":"prior"}}}',
          409,
        ),
      ),
      throwsA(
        isA<NovaMemberException>()
            .having((e) => e.message, 'reason', 'duplicate_request')
            .having((e) => e.details, 'existing request', {'id': 'prior'}),
      ),
    );
    expect(
      () => novaMemberResponse(
        http.Response(
          '{"result":{"items":[]},"error":{"code":"permission-denied","message":"not_allowed"}}',
          200,
        ),
      ),
      throwsA(
        isA<NovaMemberException>().having(
          (e) => e.code,
          'code',
          'permission-denied',
        ),
      ),
    );
    expect(
      novaMemberResponse(http.Response('{"result":{"id":"sent"}}', 200))['id'],
      'sent',
    );
  });
  test(
    'refuse non-TLS targets and URLs that could misroute member credentials',
    () {
      for (final base in [
        '',
        'http://nova.example',
        'https://',
        'https://other@nova.example',
        'https://nova.example/api?next=other',
        'https://nova.example/#fragment',
        'https://nova.example:65536',
        'https://nova.example\\other',
      ]) {
        expect(
          () => novaMemberEndpoint('worldSync', baseUrl: base),
          throwsFormatException,
          reason: base,
        );
      }
      for (final name in [
        '../health',
        'subscriptionCheckout',
        'world',
        'nchatClan?op=delete',
      ]) {
        expect(
          () => novaMemberEndpoint(name),
          throwsFormatException,
          reason: name,
        );
      }
    },
  );
}
