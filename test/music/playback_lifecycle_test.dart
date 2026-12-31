import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';

import 'music_fixtures.dart';

class _Focus extends FocusBridge {
  Completer<void>? gate;
  final acquiring = Completer<void>();

  @override
  Future<void> send(String command, [Object? argument]) async {
    await super.send(command, argument);
    if (command != 'acquireFocus') return;
    if (!acquiring.isCompleted) acquiring.complete();
    await gate?.future;
  }
}

class _Related extends FixtureRepository {
  final pending = Completer<List<MusicTrack>>();

  @override
  Future<List<MusicTrack>> fetchRelatedSongs(
    MusicTrack track, {
    bool refresh = false,
  }) => pending.future;
}

class _PauseGate extends TestTransport {
  final pending = Completer<void>();

  @override
  Future<void> pause() async {
    await super.pause();
    await pending.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Box box;
  late MusicController music;
  late _Focus focus;
  final media = MediaAudioCoordinator.instance;

  MusicController open({FixtureRepository? repository}) => MusicController(
    storage: box,
    playback: focus = _Focus(),
    repository: repository ?? FixtureRepository(),
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nova-playback');
    box = await Hive.openBox('playback', path: dir.path);
    music = open();
  });

  tearDown(() async {
    music.dispose();
    await box.close();
    await dir.delete(recursive: true);
  });

  test(
    'leaving during an OS focus request does not reopen the player',
    () async {
      final gate = focus.gate = Completer<void>();
      final pending = music.playCollection(soundtracks());
      await focus.acquiring.future;
      final request = music.playbackRequest;
      music.closeTransport(request);
      gate.complete();
      await pending;
      expect(music.attachTransport(request, TestTransport()), isFalse);
      expect(music.needsPlayerPresentation, isFalse);
      expect(music.loading, isFalse);
      expect(music.history, isEmpty);
      expect(media.activeOwner, MediaAudioOwner.none);
      await music.toggle();
      expect(music.playbackRequest, isNot(request));
      expect(music.needsPlayerPresentation, isTrue);
    },
  );

  test(
    'a denied OS focus request leaves a retryable queue and no transport',
    () async {
      final gate = focus.gate = Completer<void>();
      final pending = music.start(soundtracks(), 1);
      await focus.acquiring.future;
      gate.completeError(PlatformException(code: 'music_focus'));
      await pending;
      expect(music.failed, isTrue);
      expect(music.canAttachTransport, isFalse);
      expect(media.activeOwner, MediaAudioOwner.none);
      focus.gate = null;
      await music.toggle();
      TestTransport.playing(music);
      expect(music.current!.id, 'soundtrackB');
      expect(music.failed, isFalse);
      expect(music.playing, isTrue);
    },
  );

  test(
    'a call waits for a pending manual pause before acquiring audio',
    () async {
      await music.playCollection(soundtracks());
      final frame = _PauseGate();
      expect(music.attachTransport(music.playbackRequest, frame), isTrue);
      music.transportReady(frame);
      music.transportUpdate(frame, 1, 12000, 192000);
      final pausing = music.pause();
      final sessions = AudioSessionManager.instance;
      final request = sessions.acquire(AudioUse.call);
      await pumpEventQueue();
      expect(sessions.activeUse, isNull);
      frame.pending.complete();
      await pausing;
      final call = (await request)!;
      addTearDown(call.release);
      expect(call.isActive, isTrue);
      music.transportUpdate(frame, 2, 13000, 192000);
      await call.release();
      music.transportUpdate(frame, 1, 14000, 192000);
      expect(music.playing, isFalse);
      expect(music.position.value, 12000);
      expect(frame.calls.last, 'pause');
    },
  );

  test(
    'shuffle repeat-all visits each occurrence once per full cycle',
    () async {
      final tracks = [...soundtracks(), testVideo('new_video01')];
      await music.playCollection(tracks, shuffled: true);
      await music.cycleRepeat();
      await music.cycleRepeat();
      for (var cycle = 0; cycle < 3; cycle++) {
        final played = <String>[];
        for (var i = 0; i < tracks.length; i++) {
          final track = music.current!;
          played.add(track.id);
          final frame = TestTransport.playing(music);
          music.transportUpdate(
            frame,
            0,
            track.seconds * 1000,
            track.seconds * 1000,
          );
          await pumpEventQueue();
          expect(music.current!.id, isNot(track.id));
        }
        expect(played, unorderedEquals(tracks.map((t) => t.id)));
      }
    },
  );

  test('ten seconds heard qualifies once; skipping at 30s is neutral; seek is not a listen', () async {
    final [a, b] = soundtracks();
    await music.start([a, b], 0);
    final first = TestTransport.playing(music, position: 9999);
    expect(music.taste.dialWeight(a, DateTime.now()), isNull);
    expect(music.speedDial(), isEmpty);
    music.transportUpdate(first, 1, 10000, 192000);
    expect(music.speedDial(), [a]);
    music.transportUpdate(first, 1, 30000, 192000);
    expect(music.taste.dialWeight(a, DateTime.now())!.plays, closeTo(1, .001));
    await music.next();
    expect(music.taste.signal(a), 0);
    final second = TestTransport.playing(music, position: 1000);
    await music.seek(176000);
    music.transportUpdate(second, 1, 179000, 192000);
    await music.next();
    expect(music.taste.dialWeight(b, DateTime.now()), isNull);
    expect(music.taste.signal(b), -1);
    TestTransport.playing(music, position: 154000);
    await music.next();
    expect(music.taste.signal(a), 1);
  });

  test('near-end radio preserves manual order, earlier songs and cleared ownership', () async {
    final tracks = [
      for (var n = 0; n < 5; n++) testVideo('manual0000$n', artist: 'Band $n'),
    ];
    final extra = testVideo('radio000001', artist: 'Band 9');
    await music.start(tracks, 0);
    music.relatedNotifier.value = [extra];
    TestTransport.playing(music);
    expect(music.queue, tracks);
    await music.next();
    music.relatedNotifier.value = [tracks.first, extra, extra];
    TestTransport.playing(music);
    expect(music.queue, [...tracks, extra]);
    expect(music.needsPlayerPresentation, isFalse);
    music.setAutoplay(false);
    expect(music.queue, tracks);
    await music.clearUpNext();
    expect(music.queue, tracks.take(2));
  });

  test('clearing history cannot discard the next confirmed playback', () async {
    await music.start(soundtracks(), 0);
    TestTransport.playing(music);
    await music.next();
    final clear = music.clearHistory();
    TestTransport.playing(music);
    expect(await clear, isTrue);
    expect(music.playCounts, {'soundtrackB': 1});
    expect(music.history.single.id, 'soundtrackB');
    music.dispose();
    await box.flush();
    music = open();
    expect(music.playCounts, {'soundtrackB': 1});
    expect(music.history.single.id, 'soundtrackB');
  });

  test('only a confirmed active transport may advance a playlist', () async {
    await music.start(soundtracks(), 0);
    final frame = TestTransport.attach(music);
    music.transportUpdate(frame, 0, 192000, 192000);
    expect(music.current!.id, 'soundtrackA');
    expect(music.history, isEmpty);
    music.transportUpdate(frame, 1, 10000, 192000);
    await music.pause();
    await music.toggle();
    music.transportUpdate(frame, 0, 192000, 192000);
    expect(music.current!.id, 'soundtrackA');
    expect(music.position.value, 10000);
    music.transportUpdate(frame, 1, 16000, 192000);
    music.transportUpdate(frame, 0, 192000, 192000);
    await pumpEventQueue();
    expect(music.current!.id, 'soundtrackB');
  });
  for (final action in ['hide', 'pause', 'stop', 'change', 'call']) {
    test('$action cancels a continuation awaiting related metadata', () async {
      music.dispose();
      final related = _Related();
      music = open(repository: related);
      final [first, second] = soundtracks();
      await music.start([first], 0);
      final frame = TestTransport.playing(music);
      music.transportUpdate(frame, 0, 192000, 192000);
      switch (action) {
        case 'hide':
          music.closeTransport(music.playbackRequest);
        case 'pause':
          await music.pause();
        case 'stop':
          await music.stop();
        case 'change':
          await music.start([second], 0);
          music.closeTransport(music.playbackRequest);
        case 'call':
          final call = (await AudioSessionManager.instance.acquire(
            AudioUse.call,
          ))!;
          await call.release();
      }
      related.pending.complete([testVideo('new_video01')]);
      await pumpEventQueue();
      expect(music.queue.map((t) => t.id), [
        if (action != 'stop') action == 'change' ? second.id : first.id,
      ]);
      expect(music.playing, isFalse);
      expect(music.loading, isFalse);
      expect(music.needsPlayerPresentation, isFalse);
      expect(media.activeOwner, MediaAudioOwner.none);
    });
  }

  test(
    'a hidden failed frame cannot restart when connectivity returns',
    () async {
      await music.start(soundtracks(), 0);
      TestTransport.playing(music, position: 22500);
      focus.updates.add({'online': false});
      music.transportUnavailable(music.playbackRequest);
      music.closeTransport(music.playbackRequest);
      focus.updates.add({'online': true});
      await pumpEventQueue();
      expect(music.failed, isTrue);
      expect(music.needsPlayerPresentation, isFalse);
      expect(music.position.value, 22500);
      expect(media.activeOwner, MediaAudioOwner.none);
    },
  );

  test('selection skips unavailable entries without substituting a selected missing track', () async {
    final [a, b] = soundtracks();
    final missing = MusicTrack.fromStorage({
      'id': 'archived',
      'provider': 'unavailable',
      'title': 'Saved song',
      'artist': 'Artist',
    })!;
    await music.start([missing, a, missing, b, missing, a], 3);
    final frame = TestTransport.playing(music);
    expect(music.index, 1);
    expect(music.current, same(b));
    expect(music.queue.map((t) => t.id), [a.id, b.id, a.id]);
    await music.start([missing, b], 0);
    expect(music.playing, isTrue);
    expect(frame.calls, ['play']);
    final revision = music.queueRevision;
    await music.appendAll([
      missing,
      a,
      b,
      testVideo('new_video01'),
      testVideo('new_video01'),
    ]);
    expect(music.queueRevision, revision + 1);
    expect(music.queue.map((t) => t.id), [a.id, b.id, a.id, 'new_video01']);
    music.transportUpdate(frame, 0, 192000, 192000);
    await pumpEventQueue();
    expect(music.index, 2);
    expect(music.current!.id, a.id);
    expect(music.current, isNot(same(a)));
  });

  test(
    'shuffle history and a promoted next occurrence survive a restart',
    () async {
      final [a, b] = soundtracks();
      final c = testVideo('new_video01');
      await music.start([a, b, c, a], 0);
      await music.toggleShuffle();
      await music.playNext(b);
      await music.next();
      await music.playNext(c);
      music.dispose();
      await box.flush();
      music = open();
      expect(music.current!.id, b.id);
      await music.previous();
      expect(music.current!.id, a.id);
      await music.next();
      expect(music.current!.id, b.id);
      await music.next();
      expect(music.current!.id, c.id);
      await music.next();
      expect(music.current!.id, a.id);
      expect(music.hasUpcoming, isFalse);
    },
  );

  test(
    'made-for-kids and disabled history never contribute listening signals',
    () async {
      final child = MusicTrack.youtube(
        videoId: 'childsong01',
        title: 'Test',
        artist: 'Studio',
        seconds: 120,
        madeForKids: true,
      )!;
      final [a, b] = soundtracks();
      await music.start([child, a, b], 0);
      final frame = TestTransport.playing(music, position: 14000);
      expect(box.get('music.library.session'), isEmpty);
      final saved = box.get('music.library.queue') as List;
      expect(saved.map((item) => item['id']), [a.id, b.id]);
      music.transportUpdate(frame, 0, 120000, 120000);
      await pumpEventQueue();
      music.preferences.listenHistory = false;
      TestTransport.playing(music);
      await music.next();
      expect(music.history, isEmpty);
      expect(music.playCounts, isEmpty);
      expect(music.taste.signal(a), 0);
      expect(music.taste.signal(child), 0);
      music.preferences.listenHistory = true;
      TestTransport.playing(music);
      await music.previous();
      expect(music.taste.signal(b), -1);
      music.transportUpdate(TestTransport.playing(music), 0, 192000, 192000);
      expect(music.taste.signal(a), 1);
      expect(await music.clearHistory(), isTrue);
      expect(music.taste.signal(a), 0);
      expect(music.taste.signal(b), 0);
    },
  );

  test(
    'library refresh preserves duplicate dates, frame identity and position',
    () async {
      final song = soundtracks().first;
      music.createPlaylist('One', [song, song]);
      music.favorite(song);
      await music.start([song], 0);
      final frame = TestTransport.playing(music, position: 44000);
      final dates = [for (final t in music.playlists['One']!) t.addedAt];
      final replacement = testVideo(song.id, title: 'Updated');
      var notifications = 0;
      music.addListener(() => notifications++);
      music.refreshLibraryMetadata({song.id: replacement});
      expect(notifications, 1);
      expect(music.favorites.single.title, 'Updated');
      expect(music.history.single.title, 'Updated');
      expect(music.playlists['One']!.map((t) => t.title), [
        'Updated',
        'Updated',
      ]);
      expect(music.playlists['One']!.map((t) => t.addedAt), dates);
      expect(music.current, same(song));
      expect(music.playing, isTrue);
      expect(frame.calls, ['play']);
      expect(music.position.value, 44000);
    },
  );

  test(
    'failed saves roll back to the last confirmed settings and keep history',
    () async {
      await music.start(soundtracks(), 0);
      TestTransport.playing(music);
      music.setPlayerStyle(MusicPlayerStyle.vinyl);
      music.setBackgroundStyle(MusicBackgroundStyle.mesh);
      music.setLyricsOffset(700);
      await box.flush();
      await pumpEventQueue();
      await box.close();
      music.setPlayerStyle(MusicPlayerStyle.halo);
      music.setPlayerStyle(MusicPlayerStyle.polaroid);
      music.setBackgroundStyle(MusicBackgroundStyle.amoled);
      music.setLyricsOffset(-200);
      music.setAutoplay(false);
      expect(await music.clearHistory(), isFalse);
      await pumpEventQueue();
      expect(music.storageFailed, isTrue);
      expect(music.playerStyle, MusicPlayerStyle.vinyl);
      expect(music.backgroundStyle, MusicBackgroundStyle.mesh);
      expect(music.autoplay, isTrue);
      expect(music.lyricsOffsetMs, 700);
      expect(music.history.single.id, 'soundtrackA');
    },
  );
}
