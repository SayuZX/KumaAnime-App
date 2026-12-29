import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/theme/app_theme.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _track = MusicTrack.fromStorage({
  'id': 'A1',
  'title': 'Song',
  'artist': 'Artist',
  'art': '',
  'path': '/song',
  'seconds': 240,
})!;

class _Playback implements MusicPlayback {
  final _updates = StreamController<Map>.broadcast(sync: true);

  @override
  Stream<Map> get events => _updates.stream;

  @override
  Future<void> send(String command, [Object? argument]) async {
    if (command != 'setQueue' && command != 'seek') return;
    _updates.add({
      'id': _track.id,
      'index': 0,
      'playing': true,
      'loading': false,
      'position': command == 'seek' ? argument as int : 0,
      'duration': _track.seconds * 1000,
      'repeat': 0,
      'shuffle': false,
    });
  }

  @override
  void dispose() => _updates.close();
}

Future<MusicController> _showLyrics(
  WidgetTester tester,
  LyricsData lyrics, {
  String language = 'en',
}) async {
  final previous = currentUserSettings;
  currentUserSettings = SettingsModal.fromMap({});
  addTearDown(() {
    currentUserSettings = previous;
  });
  final storage = await Hive.openBox('lyrics_test', bytes: Uint8List(0));
  final music = MusicController(
    storage: storage,
    playback: _Playback(),
    catalog: MusicCatalog(
      client: MockClient((_) async => fail('Unexpected request')),
    ),
  );
  addTearDown(() async {
    music.dispose();
    MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
    await storage.close();
  });
  music.preferences.animatedBackground = false;
  music.setPlayerStyle(MusicPlayerStyle.lyricsFirst);
  await music.start([_track], 0);
  music.lyricsNotifier.value = lyrics;
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: music,
      child: MaterialApp(
        theme: AppTheme.build(appTheme),
        locale: Locale(language),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const MusicFullPlayer(),
      ),
    ),
  );
  await tester.pump();
  return music;
}

void main() {
  test(
    'file offset applies to every chorus and composes with listener offset',
    () {
      final lines = LyricsService.parseLrc(
        '\uFEFF[ar:Artist]\r\n'
        '[01:00.004] [0:7.5]<0:07.50>Sing <0:07.90>again\r\n'
        '[00:00.12]Opening\r\n'
        '[00:09:42]Verse\r\n'
        '[OFFSET: +250]',
      );
      expect(lines.map((l) => (l.timeMs, l.text)), [
        (0, 'Opening'),
        (7250, 'Sing again'),
        (9170, 'Verse'),
        (59754, 'Sing again'),
      ]);
      final data = LyricsData(
        trackId: 'A1',
        source: 'LRCLIB',
        syncedLines: lines,
      );
      expect(data.activeLineIndex(6999, offsetMs: 250), 0);
      expect(data.activeLineIndex(7000, offsetMs: 250), 1);
    },
  );

  test('negative offsets delay cues and blank markers do not mask vocals', () {
    final lines = LyricsService.parseLrc(
      '[offset:-350]\r[0:01]Together\r[0:01]\r[0:04]\r[0:07]Next\r'
      '[0:60]Invalid\rNot a cue [0:40] inside a sentence',
    );
    expect(lines.map((l) => (l.timeMs, l.text)), [
      (1350, 'Together'),
      (4350, ''),
      (7350, 'Next'),
    ]);
  });

  test('empty timing tags fall back to the provider’s plain verses', () async {
    const plain = 'Awal\n\nAkhir';
    final service = LyricsService(
      client: MockClient((_) async {
        final json = jsonEncode({
          'syncedLyrics': '[00:02]\n[00:50]',
          'plainLyrics': plain,
        });
        return http.Response.bytes(utf8.encode(json), 200);
      }),
    );
    addTearDown(service.dispose);
    final data = await service.fetchLyrics(_track);
    expect(data?.isSynced, isFalse);
    expect(data?.plainLyrics, plain);
  });

  testWidgets(
    'long seeks, manual browsing and resume keep wrapped lines in view',
    (tester) async {
      final music = await _showLyrics(
        tester,
        LyricsData(
          trackId: 'A1',
          source: 'LRCLIB',
          syncedLines: [
            for (var i = 1; i <= 200; i++)
              LyricsLine(
                timeMs: i * 1000,
                text: i > 10 && i < 140
                    ? 'A very long line that wraps many times in this narrow pane $i'
                    : 'Cue $i',
              ),
          ],
        ),
      );
      music.preferences.centeredLyrics = true;
      music.preferences.boldLyrics = true;
      await tester.pump();
      await music.seek(175000);
      await tester.pump();
      final active = find.text('Cue 175').hitTestable();
      expect(active, findsOneWidget);
      expect(tester.widget<Text>(active).textAlign, TextAlign.center);
      expect(
        DefaultTextStyle.of(tester.element(active)).style.fontWeight,
        FontWeight.w800,
      );
      await music.seek(0);
      await tester.pump();
      expect(find.text('Cue 1').hitTestable(), findsOneWidget);
      music.setLyricsOffset(250);
      await tester.pump();
      await tester.tap(find.text('Cue 2'));
      await tester.pump();
      expect(music.position.value, 1750);
      await tester.drag(find.text('Cue 4'), const Offset(0, -120));
      await tester.pump();
      await music.seek(190000);
      await tester.pump();
      expect(find.text('Cue 190'), findsNothing);
      await tester.tap(find.text('Follow lyrics'));
      await tester.pump();
      expect(find.text('Cue 190').hitTestable(), findsOneWidget);
      await tester.drag(find.text('Cue 192'), const Offset(0, -120));
      await tester.pumpAndSettle();
      await music.seek(4000);
      await tester.pump();
      expect(find.text('Follow lyrics'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Cue 4').hitTestable(), findsOneWidget);
      expect(find.text('Follow lyrics'), findsNothing);
    },
  );

  testWidgets(
    'plain lyrics respect reading preferences without seek controls',
    (tester) async {
      const plain = 'Baris satu\n\nBaris berikutnya';
      final music = await _showLyrics(
        tester,
        const LyricsData(trackId: 'A1', source: 'LRCLIB', plainLyrics: plain),
        language: 'id',
      );
      music.preferences.centeredLyrics = true;
      music.preferences.boldLyrics = true;
      await tester.pump();
      final text = tester.widget<Text>(find.text(plain));
      expect(text.textAlign, TextAlign.center);
      expect(text.style!.fontWeight, FontWeight.w800);
      expect(find.textContaining('Lirik tidak tersinkron'), findsOneWidget);
      expect(find.text('Ikuti lirik'), findsNothing);
      expect(find.text('+0.00s'), findsNothing);
    },
  );
}
