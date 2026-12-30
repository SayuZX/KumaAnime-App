import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';

void main() {
  test(
    'release channels and signing environments cannot silently cross over',
    () {
      for (final channel in ['beta', 'nightly', 'internal']) {
        expect(
          MusicConfiguration.environmentFor(release: true, channel: channel),
          MusicEnvironment.staging,
        );
        expect(
          MusicConfiguration.environmentFor(
            release: true,
            channel: channel,
            explicit: 'production',
          ),
          isNull,
        );
      }
      expect(
        MusicConfiguration.environmentFor(release: true, channel: 'stable'),
        MusicEnvironment.production,
      );
      expect(
        MusicConfiguration.environmentFor(
          release: true,
          channel: 'stable',
          explicit: 'development',
        ),
        isNull,
      );
      expect(
        MusicConfiguration.environmentFor(release: true, channel: 'unknown'),
        isNull,
      );
      expect(
        MusicConfiguration.environmentFor(release: false, channel: 'stable'),
        MusicEnvironment.development,
      );
      expect(MusicConfiguration.validKey('AIza${'s' * 35}'), isTrue);
      for (final value in [
        '',
        'YOUTUBE_API_KEY',
        'some-key',
        'AIza${'s' * 35}\n',
      ]) {
        expect(MusicConfiguration.validKey(value), isFalse);
      }
    },
  );

  test('ambiguous IDs remain unavailable; refresh cannot guess a song from a title or overwrite a replacement', () async {
    final box = await Hive.openBox(
      'music_upgrade_metadata',
      bytes: Uint8List(0),
    );
    addTearDown(box.close);
    const id = 'video000001';
    const old = {
      'id': id,
      'title': 'Fixture',
      'artist': 'Studio',
      'path': '/anon/1',
      'seconds': 180,
    };
    final stale = {
      ...old,
      'provider': 'youtube',
      'fetchedAt': DateTime(2000).millisecondsSinceEpoch,
    };
    await box.put('music.youtube.playlists', {
      'Previous': [old, old, stale],
    });
    final store = MusicLibraryStore(box);
    final saved = store.readPlaylists()['Previous']!;
    expect(saved.map((track) => track.isYouTube), [false, false, true]);
    expect(saved.first.source.hasScheme, isFalse);
    expect(saved.first.art, isEmpty);
    expect(saved.last.title, isNot('Fixture'));
    var requests = 0;
    final repository = MusicRepository(
      dataApi: YouTubeDataApiClient(
        apiKey: 'test-key',
        client: MockClient((request) async {
          requests++;
          expect(request.url.pathSegments.last, 'videos');
          expect(request.url.queryParameters['id'], id);
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': id,
                  'snippet': {
                    'title': 'Latest title',
                    'channelTitle': 'Studio',
                    'categoryId': '10',
                  },
                  'contentDetails': {'duration': 'PT3M'},
                },
              ],
            }),
            200,
          );
        }),
      ),
    );
    addTearDown(repository.dispose);
    expect(await repository.refreshLibrary(saved.take(2)), isEmpty);
    final fresh = await repository.refreshLibrary([...saved, ...saved]);
    expect(requests, 1);
    expect(fresh[id]?.title, 'Latest title');
    expect(await repository.refreshLibrary(fresh.values), isEmpty);
    expect(requests, 1);
  });
}
