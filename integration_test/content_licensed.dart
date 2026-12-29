import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums.dart' show SubtitleFormat;
import 'package:kumaanime/core/commons/subtitleParsers/subtitleParsers.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/downloads/queue.dart';
import 'package:kumaanime/features/content/downloads/storage.dart';
import 'package:kumaanime/features/content/playback/captions.dart';
import 'package:kumaanime/features/content/playback/engine.dart';
import 'package:kumaanime/features/content/reader/images.dart';
import 'package:kumaanime/features/content/reader/reading.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

/// Opt in using the live gateway's freshly resolved public-domain and CC grants.
/// Neither URLs nor content are included in the application build.
void licensedMediaTests() {
  const input = String.fromEnvironment('NOVA_QA_GRANTS');
  if (input.isEmpty) return;
  final grants = jsonDecode(utf8.decode(base64Decode(input))) as ContentData;
  if (grants['subtitle'] case final ContentData data) {
    test(
      'licensed Indonesian VTT: real cues preserve start and end boundaries',
      () async {
        final track = ContentSource.fromMap(data);
        expect(track.language, 'id');
        expect(track.license, isNotEmpty);
        expect(track.format, 'vtt');
        final cues = await Subtitleparsers()
            .parseSubsFromUrl(
              track.url,
              SubtitleFormat.VTT,
              headers: const {
                'User-Agent':
                    'NovaContent/1.0 (https://github.com/SayuZX/KumaAnime-App)',
              },
            )
            .timeout(const Duration(seconds: 15));
        final index = CaptionIndex(cues);
        expect(cues.first.dialogue.trim(), isNotEmpty);
        expect(index.at(cues.first.start), contains(cues.first));
        expect(index.at(cues.first.end), isNot(contains(cues.first)));
        debugPrint('NOVA_CAPTIONS id ${cues.length}');
      },
    );
  }
  if (grants['adaptive'] case final ContentData data) {
    final unit = ContentUnit.fromMap(data);
    for (final format in ['hls', 'dash']) {
      testWidgets('licensed $format opens paused before watch authorization', (
        tester,
      ) async {
        MediaKit.ensureInitialized();
        final source = unit.sources.singleWhere((s) => s.format == format);
        final engine = CatalogEngine();
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: Builder(builder: engine.buildVideoSurface)),
            ),
          );
          await tester.pump();
          await engine.prepare(source, NovaMediaSource(url: source.url));
          expect(engine.duration.inSeconds, greaterThan(1));
          expect(engine.canPlay, isFalse);
          expect(engine.snapshot.value.position, Duration.zero);
          debugPrint(
            'NOVA_MANIFEST $format ${engine.duration.inMilliseconds}ms',
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await engine.dispose();
        }
      });
    }
  }
  for (final key in ['strip', 'short']) {
    testWidgets('licensed $key: Wi-Fi queue, restart, offline decode and cleanup', (
      tester,
    ) async {
      final grant = grants[key] as ContentData;
      final item = ContentItem.fromMap(grant['item']);
      final unit = ContentUnit.fromMap(grant['unit']);
      final dir = await Directory.systemTemp.createTemp('nova-media-');
      var bytes = 0;
      final completed = Completer<DownloadEntry>();
      Future<DownloadQueue> open() async {
        final box = await Hive.openBox('content_$key', path: dir.path);
        final queue = DownloadQueue(
          store: DownloadStore(box, dir, 'integration'),
          resolve: (id, unitId, cancel) async {
            expect(id, item.id);
            expect(unitId, unit.id);
            return unit;
          },
          available: NChatUsage.instance.availableSpace,
          recordTraffic: (n) => bytes += n,
          finished: completed.complete,
          wifiOnly: true,
          limit: 1,
        );
        await queue.restore(0);
        return queue;
      }

      var queue = await open();
      try {
        expect(await queue.enqueue(item, [unit]), 1);
        expect(queue.waiting, DownloadWait.wifi);
        queue.network(wifi: true, blockBackground: false, retentionDays: 0);
        final entry = await completed.future.timeout(
          const Duration(seconds: 65),
        );
        expect(entry.problem, isNull);
        expect(entry.saved, isTrue);
        expect(bytes, greaterThan(0));
        await queue.close();
        queue = await open();
        final saved = await queue.local(item.id, unit.id);
        expect(saved, isNotNull);
        if (item.readable) {
          final page = (await ReaderImage.open(
            saved!.pages.first,
            local: true,
            crop: false,
            visible: () => true,
          ))!;
          const budget = ReaderBudget(
            low: true,
            quality: ReaderQuality.economical,
          );
          final tile = await page.load(
            page.region.slice(0, 400),
            500,
            budget,
            () => true,
          );
          expect(tile, isNotNull);
          expect(tile!.height * tile.width, lessThanOrEqualTo(budget.pixels));
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: RawImage(image: tile),
            ),
          );
          await tester.pump();
          expect(find.byType(RawImage), findsOneWidget);
          debugPrint(
            'NOVA_READER ${page.original.width}x${page.original.height} tile ${tile.width}x${tile.height}, $bytes bytes',
          );
          await tester.pumpWidget(const SizedBox.shrink());
          tile.dispose();
          await readerChannel.invokeMethod<void>('release');
        } else {
          MediaKit.ensureInitialized();
          final engine = CatalogEngine();
          final audio = MediaAudioCoordinator.instance;
          try {
            final source = saved!.sources.single;
            expect(source.downloadable, isTrue);
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: Builder(builder: engine.buildVideoSurface),
                ),
              ),
            );
            await tester.pump();
            await engine.prepare(
              source,
              NovaMediaSource(url: source.url, offline: true),
            );
            expect(engine.duration.inMilliseconds, greaterThan(1000));
            await audio.claimForVideo();
            await engine.authorize(Duration.zero);
            expect(
              engine.canPlay,
              isTrue,
              reason: 'Offline video must have focus and a visible activity',
            );
            final failures = <String>[];
            final errors = engine.errors.listen(
              (error) => failures.add(error.code),
            );
            try {
              await engine.play();
              // A test binding renders textures only during a pump. A paused
              // raster thread otherwise fills the Android surface's queue.
              final watch = Stopwatch()..start();
              while (engine.snapshot.value.position.inMilliseconds < 500 &&
                  failures.isEmpty &&
                  watch.elapsed.inSeconds < 15) {
                await tester.pump(const Duration(milliseconds: 60));
              }
              expect(failures, isEmpty);
              expect(
                engine.snapshot.value.position.inMilliseconds,
                greaterThanOrEqualTo(500),
                reason: 'Player state: ${engine.snapshot.value.status.name}',
              );
            } finally {
              await errors.cancel();
            }
            await engine.pause();
            debugPrint(
              'NOVA_OFFLINE_VIDEO ${source.format} ${source.height}p ${engine.duration.inMilliseconds}ms ${engine.snapshot.value.position.inMilliseconds}ms, $bytes bytes',
            );
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await engine.dispose();
            audio.release(MediaAudioOwner.video);
          }
        }
        await queue.remove(queue.entries.single);
        expect(await queue.local(item.id, unit.id), isNull);
        expect(queue.usedBytes.value, 0);
      } finally {
        await queue.close();
        await dir.delete(recursive: true);
      }
    });
  }
}
