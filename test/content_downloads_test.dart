import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/downloads/permission.dart';
import 'package:kumaanime/features/content/downloads/queue.dart';
import 'package:kumaanime/features/content/downloads/storage.dart';
import 'package:kumaanime/features/content/downloads/transfer.dart';
import 'package:kumaanime/features/content/playback/policy.dart'
    show sourceRejection;
import 'package:kumaanime/features/content/reader/reading.dart'
    show validateChapter;

const _url = 'https://media.example.org/feature.webm';
const _license = 'Author · CC BY 4.0';
const _video = <int>[
  0x1a,
  0x45,
  0xdf,
  0xa3,
  1,
  0,
  0,
  0,
  0,
  0,
  0,
  31,
  66,
  134,
  129,
  1,
];
const _subtitle = 'WEBVTT\n\n00:00.000 --> 00:03.000\nHalo\n';
final _today = DateTime.utc(2026, 1, 1);
final _film = ContentItem.fromMap({
  'id': 'provider:film',
  'kind': 'movie',
  'title': 'Film',
  'provider': 'provider',
  'license': _license,
});
final _comic = ContentItem.fromMap({
  'id': 'provider:book',
  'kind': 'comic',
  'title': 'Book',
  'provider': 'provider',
  'license': _license,
});
ContentData _source([ContentData extra = const {}]) => {
  'id': '720p',
  'provider': 'provider',
  'label': '720p',
  'format': 'webm',
  'url': _url,
  'height': 720,
  'license': _license,
  'downloadable': true,
  ...extra,
};
ContentUnit _unit(String id, [ContentData extra = const {}]) =>
    ContentUnit.fromMap({
      'id': id,
      'title': 'Title',
      'provider': 'provider',
      'license': _license,
      'downloadable': true,
      'url': 'https://media.example.org/credits',
      'sources': [_source()],
      ...extra,
    });

Future<void> _until(DownloadEntry entry, DownloadState state) async {
  if (entry.state == state) return;
  final result = Completer<void>();
  void listen() {
    if (!result.isCompleted && entry.state == state) result.complete();
  }

  entry.addListener(listen);
  try {
    await result.future.timeout(const Duration(seconds: 4));
  } finally {
    entry.removeListener(listen);
  }
}

void main() {
  test('source, page and unit grants cannot authorize one another or bypass expiry', () {
    final past = _today.subtract(const Duration(seconds: 1)).toIso8601String();
    for (final override in <ContentData>[
      {'downloadable': false},
      {'license': ''},
      {'drm': 'widevine'},
      {'encrypted': true},
      {'provider': 'different'},
      {'format': 'hls'},
      {'format': 'dash'},
      {'url': 'https://media.example.org/show.m3u8'},
      {'url': 'http://media.example.org/feature.webm'},
      {'url': 'file:///private/data.webm'},
      {'url': 'https://127.0.0.1/file.mp4'},
      {'expiresAt': past},
      {'offlineExpiresAt': 'bad'},
    ]) {
      final denied = _unit('1', {
        'sources': [_source(override)],
      });
      expect(
        () => DownloadPlan.resolve(_film, denied, unitId: '1', now: _today),
        throwsA(DownloadProblem.rights),
        reason: '$override',
      );
    }
    for (final override in <ContentData>[
      {'downloadable': false},
      {'pageCount': 2},
      {
        'pages': ['https://media.example.org/1.jpg', ''],
      },
      {'expiresAt': past},
      {'drm': true},
      {'license': ''},
      {'provider': 'different'},
      {'id': '2'},
      {'release': _today.add(const Duration(days: 1)).toIso8601String()},
    ]) {
      final denied = _unit('1', {
        'pages': ['https://media.example.org/1.jpg'],
        ...override,
      });
      expect(
        () => DownloadPlan.resolve(_comic, denied, unitId: '1', now: _today),
        throwsA(isA<DownloadProblem>()),
        reason: '$override',
      );
    }
    expect(
      () => DownloadPlan.resolve(
        _film,
        _unit('1'),
        unitId: '1',
        now: _today,
        height: 360,
      ),
      throwsA(DownloadProblem.quality),
    );
  });

  group('private offline transfers', () {
    late Directory temp;
    late DownloadQueue queue;
    late DateTime now;
    late http.Client Function() connection;
    late DownloadResolver resolve;
    late List<String> resolutions;
    late List<DownloadEntry> completed;
    late int traffic;
    int? free;

    Future<DownloadQueue> open(String owner) async {
      final box = await Hive.openBox('download_$owner', path: temp.path);
      final q = DownloadQueue(
        store: DownloadStore(box, temp, owner),
        resolve: (id, unit, cancel) => resolve(id, unit, cancel),
        now: () => now,
        client: () => connection(),
        available: () async => free,
        recordTraffic: (n) => traffic += n,
        finished: completed.add,
        wifiOnly: true,
        limit: 2,
      );
      await q.restore(7);
      q.network(wifi: false, blockBackground: false, retentionDays: 7);
      return q;
    }

    void online() =>
        queue.network(wifi: true, blockBackground: false, retentionDays: 7);

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('nova-downloads-');
      now = _today;
      resolutions = [];
      completed = [];
      traffic = 0;
      free = null;
      connection = () =>
          MockClient((_) async => http.Response.bytes(_video, 200));
      resolve = (id, unit, cancel) async {
        resolutions.add(unit);
        return _unit(unit);
      };
      queue = await open('alice');
    });
    tearDown(() async {
      await queue.close();
      await temp.delete(recursive: true);
    });

    test('bounded batch reacts to Wi-Fi and background changes, respects user pause and cancels the resolver', () async {
      final third = Completer<void>();
      final finished = Completer<void>();
      final blocked = <String, Completer<ContentUnit>>{};
      var inflight = 0, peak = 0;
      resolve = (id, unit, cancel) async {
        resolutions.add(unit);
        inflight++;
        if (inflight > peak) peak = inflight;
        final request = blocked[unit] = Completer<ContentUnit>();
        if (unit == '3' && !third.isCompleted) third.complete();
        if (resolutions.length == 5) finished.complete();
        cancel.then((_) {
          if (!request.isCompleted)
            request.completeError(const ContentFailure('cancelled'));
        });
        try {
          return await request.future;
        } finally {
          inflight--;
        }
      };
      expect(
        await queue.enqueue(_film, [
          _unit('1'),
          _unit('2'),
          _unit('3'),
          _unit('3'),
        ]),
        3,
      );
      final a = queue.find(_film.id, '1')!,
          b = queue.find(_film.id, '2')!,
          c = queue.find(_film.id, '3')!;
      expect(resolutions, isEmpty);
      online();
      expect(resolutions, ['1', '2']);
      queue.pause(a);
      await third.future.timeout(const Duration(seconds: 3));
      expect(resolutions, ['1', '2', '3']);
      queue.network(wifi: true, blockBackground: true, retentionDays: 7);
      expect(b.state, DownloadState.queued);
      expect(c.state, DownloadState.queued);
      online();
      await finished.future.timeout(const Duration(seconds: 3));
      expect(a.state, DownloadState.paused);
      await queue.remove(c);
      expect(queue.find(_film.id, '3'), isNull);
      blocked['2']!.complete(_unit('2'));
      await _until(b, DownloadState.saved);
      expect(peak, 2);
      expect(completed.map((e) => e.unit.id), ['2']);
      expect(await queue.local(_film.id, '1'), isNull);
    });

    test('failed range resumes only with a matching validator and never corrupts a replacement', () async {
      for (final partial in [true, false]) {
        final dest = File('${temp.path}/$partial.webm');
        final asset = DownloadAsset(Uri.parse(_url), 'webm', _video.length);
        var requests = 0;
        final client = MockClient.streaming((request, _) async {
          if (requests++ == 0) {
            return http.StreamedResponse(
              Stream.value(_video.sublist(0, 8)),
              200,
              contentLength: _video.length,
              headers: {'etag': '"a"'},
            );
          }
          expect(request.headers['Range'], 'bytes=8-');
          expect(request.headers['If-Range'], '"a"');
          return partial
              ? http.StreamedResponse(
                  Stream.value(_video.sublist(8)),
                  206,
                  contentLength: 8,
                  headers: {'etag': '"a"', 'content-range': 'bytes 8-15/16'},
                )
              : http.StreamedResponse(
                  Stream.value(_video),
                  200,
                  contentLength: _video.length,
                  headers: {'etag': '"b"'},
                );
        });
        final transfer = AssetTransfer(client, () {}, (n) => traffic += n);
        Future<int> fetch() => transfer.fetch(
          asset,
          dest,
          progress: (n, t) {},
          available: () async => null,
        );
        await expectLater(fetch(), throwsA(DownloadProblem.unavailable));
        expect(await dest.exists(), isFalse);
        expect(await fetch(), _video.length);
        expect(await dest.readAsBytes(), _video);
        expect(await File('${dest.path}.part').exists(), isFalse);
      }
      expect(traffic, 40);
    });

    test('refuses a mismatched 206 offset, playlists, redirects, no-store and HTML', () async {
      final dest = File('${temp.path}/range.webm');
      final asset = DownloadAsset(Uri.parse(_url), 'webm', 0);
      for (final response in [
        http.Response.bytes(
          _video.sublist(8),
          206,
          headers: {'content-range': 'bytes 7-14/15', 'etag': '"one"'},
        ),
        http.Response('#EXTM3U\n', 200),
        http.Response('<html>captcha</html>', 200),
        http.Response.bytes(
          _video,
          302,
          headers: {'location': 'https://media.example.org/other'},
        ),
        http.Response.bytes(
          _video,
          200,
          headers: {'cache-control': 'private, no-store'},
        ),
      ]) {
        await File('${dest.path}.part').writeAsBytes(_video.sublist(0, 8));
        await File('${dest.path}.validator').writeAsString('"one"');
        final transfer = AssetTransfer(
          MockClient((_) async => response),
          () {},
          (n) => traffic += n,
        );
        await expectLater(
          transfer.fetch(
            asset,
            dest,
            progress: (n, t) {},
            available: () async => null,
          ),
          throwsA(isA<DownloadProblem>()),
        );
        expect(await dest.exists(), isFalse);
      }
    });

    test('mid-file pause survives restart, rechecks permission and resumes the exact suffix', () async {
      final wrote = Completer<void>();
      final gate = Completer<void>();
      var requests = 0;
      Stream<List<int>> split() async* {
        yield _video.sublist(0, 8);
        wrote.complete();
        await gate.future;
        yield _video.sublist(8);
      }

      connection = () => MockClient.streaming((request, _) async {
        if (requests++ == 0) {
          return http.StreamedResponse(
            split(),
            200,
            contentLength: 16,
            headers: {'etag': '"a"'},
          );
        }
        expect(request.headers['Range'], 'bytes=8-');
        expect(request.headers['If-Range'], '"a"');
        return http.StreamedResponse(
          Stream.value(_video.sublist(8)),
          206,
          contentLength: 8,
          headers: {'etag': '"a"', 'content-range': 'bytes 8-15/16'},
        );
      });
      await queue.configure(slots: 1);
      await queue.enqueue(_film, [_unit('film')]);
      online();
      await wrote.future.timeout(const Duration(seconds: 3));
      queue.pause(queue.entries.single);
      gate.complete();
      await queue.close();
      queue = await open('alice');
      online();
      final entry = queue.entries.single;
      expect(queue.limit, 1);
      expect(entry.state, DownloadState.paused);
      expect(queue.usedBytes.value, 8);
      expect(await queue.local(_film.id, 'film'), isNull);
      queue.resume(entry);
      await _until(entry, DownloadState.saved);
      expect(resolutions, ['film', 'film']);
      expect(traffic, 16);
      final file = File.fromUri(
        Uri.parse((await queue.local(_film.id, 'film'))!.sources.single.url),
      );
      expect(await file.readAsBytes(), _video);
    });

    test(
      'auto cleanup removes old failed partials without touching paused work',
      () async {
        connection = () => MockClient.streaming(
          (request, _) async => http.StreamedResponse(
            Stream.value(_video.sublist(0, 8)),
            200,
            contentLength: 16,
            headers: {'etag': '"a"'},
          ),
        );
        await queue.enqueue(_film, [_unit('1'), _unit('2')]);
        queue.pause(queue.entries.last);
        online();
        final failed = queue.entries.first;
        await _until(failed, DownloadState.failed);
        final folder = queue.store.directory(failed);
        expect(queue.usedBytes.value, 8);
        await queue.close();
        now = now.add(const Duration(days: 8));
        queue = await open('alice');
        expect(await folder.exists(), isFalse);
        expect(queue.entries.single.unit.id, '2');
        expect(queue.entries.single.state, DownloadState.paused);
        expect(queue.usedBytes.value, 0);
      },
    );

    test('returning after a suspended deadline retires failed files even on unchanged Wi-Fi', () async {
      free = 1;
      await queue.enqueue(_film, [_unit('1'), _unit('2')]);
      queue.pause(queue.entries.last);
      online();
      final failed = queue.entries.first;
      await _until(failed, DownloadState.failed);
      await Future<void>.value();
      now = now.add(const Duration(days: 7));
      online();
      expect(failed.state, DownloadState.removing);
      await queue.close();
      queue = await open('alice');
      expect(queue.entries.single.state, DownloadState.paused);
    });

    test('a malformed comic page does not discard earlier pages on restart and retry', () async {
      final requests = <String>[];
      resolve = (_, unit, _) async => _unit(unit, {
        'pages': [
          'https://media.example.org/1.png',
          'https://media.example.org/2.png',
        ],
      });
      connection = () => MockClient((request) async {
        requests.add(request.url.path);
        if (requests.length == 2)
          return http.Response('<html>Maintenance</html>', 200);
        return MockClient.pngResponse();
      });
      await queue.enqueue(_comic, [_unit('1')]);
      online();
      final failed = queue.entries.single;
      await _until(failed, DownloadState.failed);
      expect(failed.problem, DownloadProblem.invalid);
      expect(await queue.local(_comic.id, '1'), isNull);
      await queue.close();
      queue = await open('alice');
      final restored = queue.entries.single;
      expect(queue.usedBytes.value, MockClient.pngResponse().bodyBytes.length);
      queue.resume(restored);
      online();
      await _until(restored, DownloadState.saved);
      expect(requests, ['/1.png', '/2.png', '/2.png']);
      expect((await queue.local(_comic.id, '1'))!.pages, hasLength(2));
    });

    test('chapter retry keeps complete pages, survives reopening, and never exposes a missing page', () async {
      final pages = [
        for (var i = 1; i <= 3; i++) 'https://media.example.org/$i.png',
      ];
      final hits = <String>[];
      resolve = (id, unit, cancel) async => _unit(unit, {
        'pages': pages,
        'pageCount': 3,
        'pageCaptions': ['Hari pertama', '', 'Hari terakhir'],
        'license': '$_license · Translator',
      });
      connection = () => MockClient((request) async {
        hits.add(request.url.path);
        if (hits.length == 2) return http.Response('', 503);
        return MockClient.pngResponse();
      });
      await queue.enqueue(_comic, [_unit('1')]);
      final entry = queue.entries.single;
      online();
      await _until(entry, DownloadState.failed);
      expect(await queue.local(_comic.id, '1'), isNull);
      queue.resume(entry);
      await _until(entry, DownloadState.saved);
      expect(hits, ['/1.png', '/2.png', '/2.png', '/3.png']);
      await queue.close();
      queue = await open('bob');
      expect(await queue.local(_comic.id, '1'), isNull);
      await queue.close();
      queue = await open('alice');
      final result = (await queue.local(_comic.id, '1'))!;
      validateChapter(
        result,
        id: '1',
        local: true,
        now: now,
      );
      expect(result.license, contains('Translator'));
      expect(result.data['pageCaptions'], ['Hari pertama', '', 'Hari terakhir']);
      expect(result.pages, hasLength(3));
      for (final page in result.pages) {
        expect(
          await File.fromUri(Uri.parse(page)).readAsBytes(),
          MockClient.pngResponse().bodyBytes,
        );
      }
      expect(
        queue.usedBytes.value,
        3 * MockClient.pngResponse().bodyBytes.length,
      );
      await File.fromUri(Uri.parse(result.pages.last)).delete();
      expect(await queue.local(_comic.id, '1'), isNull);
      expect(queue.entries.single.state, DownloadState.failed);
    });

    test('authorized video and subtitle survive offline; non-downloadable subtitle never transferred; earliest grant expires both', () async {
      final until = now.add(const Duration(hours: 1));
      final requests = <String>[];
      resolve = (id, unit, cancel) async => _unit(unit, {
        'offlineExpiresAt': until
            .add(const Duration(days: 1))
            .toIso8601String(),
        'sources': [
          _source({
            'id': '480p',
            'height': 480,
            'url': 'https://media.example.org/480.webm',
          }),
          _source({
            'offlineExpiresAt': until.toIso8601String(),
            'url': '$_url?token=private',
            'subtitles': [
              for (final language in ['id', 'en'])
                {
                  'license': _license,
                  'url': 'https://media.example.org/$language.vtt',
                  'format': 'vtt',
                  'language': language,
                  'downloadable': language == 'id',
                  'creditUrl': 'https://media.example.org/credits',
                },
            ],
          }),
        ],
      });
      connection = () => MockClient((request) async {
        requests.add(request.url.path);
        return request.url.path.endsWith('.vtt')
            ? http.Response(_subtitle, 200)
            : http.Response.bytes(_video, 200);
      });
      await queue.enqueue(_film, [_unit('film')], height: 720);
      online();
      final entry = queue.entries.single;
      await _until(entry, DownloadState.saved);
      expect(requests, ['/feature.webm', '/id.vtt']);
      expect(entry.encode(), isNot(contains('token=private')));
      expect(entry.expiresAt!.isAtSameMomentAs(until), isTrue);
      final source = (await queue.local(_film.id, 'film'))!.sources.single;
      expect(source.height, 720);
      expect(source.url, startsWith('file:///'));
      expect(
        source.subtitles.single['creditUrl'],
        'https://media.example.org/credits',
      );
      final caption = File.fromUri(Uri.parse(source.subtitles.single['url']));
      expect(await caption.readAsString(), _subtitle);
      expect(
        queue.usedBytes.value,
        _video.length + utf8.encode(_subtitle).length,
      );
      now = until;
      expect(await queue.local(_film.id, 'film'), isNull);
      await queue.close();
      queue = await open('alice');
      expect(queue.entries, isEmpty);
      expect(await caption.exists(), isFalse);
      expect(await File.fromUri(Uri.parse(source.url)).exists(), isFalse);
    });

    test('lost permission on retry never exposes previous data, paused entries never auto-start', () async {
      free = 1;
      await queue.enqueue(_film, [_unit('1'), _unit('2')]);
      final first = queue.entries.first;
      queue.pause(queue.entries.last);
      online();
      await _until(first, DownloadState.failed);
      expect(first.problem, DownloadProblem.space);
      free = 1000;
      resolve = (id, unit, cancel) async => _unit(unit, {
        'sources': [
          _source({'downloadable': false}),
        ],
      });
      queue.resume(first);
      await _until(first, DownloadState.failed);
      expect(first.problem, DownloadProblem.rights);
      await queue.close();
      queue = await open('alice');
      online();
      expect(queue.find(_film.id, '2')!.state, DownloadState.paused);
      expect(await queue.local(_film.id, '1'), isNull);
      expect(traffic, 0);
    });

    test('missing optional subtitles leave a playable video, deletion respects unowned siblings', () async {
      resolve = (id, unit, cancel) async => _unit(unit, {
        'sources': [
          _source({
            'subtitles': [
              {
                'url': 'https://media.example.org/id.vtt',
                'format': 'vtt',
                'license': _license,
                'downloadable': true,
              },
            ],
          }),
        ],
      });
      connection = () => MockClient(
        (request) async => request.url.path.endsWith('.vtt')
            ? http.Response('', 404)
            : http.Response.bytes(_video, 200),
      );
      await queue.enqueue(_film, [_unit('film')]);
      final entry = queue.entries.single;
      online();
      await _until(entry, DownloadState.saved);
      final source = (await queue.local(_film.id, 'film'))!.sources.single;
      expect(sourceRejection(source, offline: true), isNull);
      expect(source.subtitles, isEmpty);
      final original = File(
        '${queue.store.directory(entry).path}/original.jpg',
      );
      await original.writeAsBytes([1, 2]);
      await queue.remove(entry);
      expect(await original.readAsBytes(), [1, 2]);
      expect(await File.fromUri(Uri.parse(source.url)).exists(), isFalse);
      expect(queue.usedBytes.value, 0);
    });
  });
}
