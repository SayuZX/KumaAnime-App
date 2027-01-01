import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/services/music_session_focus.dart';

/// Engine lifetime, independent of routes, activity recreation and account UI.
final class MusicAudioService {
  static Future<MusicController>? _starting;

  static Future<MusicController> initialize() =>
      _starting ??= _initialize().onError((Object error, StackTrace stack) {
        _starting = null;
        Error.throwWithStackTrace(error, stack);
      });

  static Future<MusicController> _initialize() async {
    if (!Platform.isAndroid) return MusicController();
    final session = await AudioSession.instance;
    await session.configure(
      const AudioSessionConfiguration.music().copyWith(
        androidWillPauseWhenDucked: true,
      ),
    );
    MusicAudioHandler? created;
    try {
      final handler = await AudioService.init(
        builder: () => created = MusicAudioHandler(
          MusicController(sessionFocus: MusicSessionFocus(session)),
          interruptions: session.interruptionEventStream,
          becomingNoisy: session.becomingNoisyEventStream,
        ),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'app.kumaanime.music.playback',
          androidNotificationChannelName: 'Nova Music',
          androidNotificationIcon: 'drawable/ic_launcher_monochrome',
          androidStopForegroundOnPause: true,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
      return handler.controller;
    } catch (_) {
      await created?.dispose();
      rethrow;
    }
  }
}

/// One media session for the app. A provider transport never acquires a second
/// OS audio focus request on behalf of the official YouTube Music application.
final class MusicAudioHandler extends BaseAudioHandler {
  MusicAudioHandler(
    this.controller, {
    Stream<AudioInterruptionEvent>? interruptions,
    Stream<void>? becomingNoisy,
  }) {
    controller.addListener(_schedulePublish);
    controller.position.addListener(_schedulePublish);
    _interruptions = interruptions?.listen((event) {
      unawaited(
        controller.systemInterruption(
          begin: event.begin,
          transient: event.type != AudioInterruptionType.unknown,
        ),
      );
    });
    _noisy = becomingNoisy?.listen((_) {
      if (controller.preferences.pauseOnDisconnect)
        unawaited(controller.interrupt());
    });
    _publish();
  }

  final MusicController controller;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _noisy;
  bool _disposed = false;
  bool _scheduled = false;
  bool _confirmedSession = false;
  int _queueRevision = -1;
  Object? _snapshot;
  (MusicTrack?, int)? _metadata;
  Future<void> _modes = Future.value();

  void _schedulePublish() {
    if (_disposed || _scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_disposed) _publish();
    });
  }

  MediaItem _item(MusicTrack track, {int? milliseconds}) {
    final art = Uri.tryParse(track.art);
    final duration = milliseconds ?? track.seconds * 1000;
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album:
          track.albumTitle ??
          (track.isYouTube ? 'YouTube Music' : 'Nova Music'),
      duration: duration > 0 ? Duration(milliseconds: duration) : null,
      artUri:
          art?.scheme == 'https' || (track.isNative && art?.scheme == 'file')
          ? art
          : null,
    );
  }

  void _publish() {
    final music = controller;
    final track = music.current;
    if (music.playing) _confirmedSession = true;
    if (track == null || music.failed) _confirmedSession = false;
    final active =
        (music.loading && track?.isNative == true) ||
        (_confirmedSession && (music.hasPlaybackSession || music.loading));
    final processing = !active
        ? AudioProcessingState.idle
        : music.loading
        ? AudioProcessingState.buffering
        : music.playbackCompleted
        ? AudioProcessingState.completed
        : AudioProcessingState.ready;
    final playing = active && (music.playing || music.loading);
    final snapshot = (
      track,
      music.queueRevision,
      music.index,
      processing,
      playing,
      music.canSeek,
      music.duration,
      music.speed,
      music.repeat,
      music.shuffle,
    );
    final offset = Duration(milliseconds: music.position.value);
    final previous = playbackState.value;
    if (_snapshot == snapshot &&
        (playing
            ? (previous.position - offset).inMilliseconds.abs() < 1500
            : previous.updatePosition == offset)) {
      return;
    }
    _snapshot = snapshot;
    if (_queueRevision != music.queueRevision) {
      _queueRevision = music.queueRevision;
      queue.add([for (final track in music.queue) _item(track)]);
    }
    final metadata = (track, music.duration);
    if (_metadata != metadata) {
      _metadata = metadata;
      mediaItem.add(
        track == null ? null : _item(track, milliseconds: music.duration),
      );
    }
    playbackState.add(
      PlaybackState(
        processingState: processing,
        playing: playing,
        controls: active
            ? [
                MediaControl.skipToPrevious,
                playing ? MediaControl.pause : MediaControl.play,
                MediaControl.skipToNext,
                MediaControl.stop,
              ]
            : const [],
        androidCompactActionIndices: active ? const [0, 1, 2] : const [],
        systemActions: active
            ? {
                if (music.canSeek) MediaAction.seek,
                MediaAction.setRepeatMode,
                MediaAction.setShuffleMode,
                MediaAction.skipToQueueItem,
              }
            : const {},
        updatePosition: offset,
        speed: music.speed,
        queueIndex: track == null ? null : music.index,
        repeatMode: switch (music.repeat) {
          1 => AudioServiceRepeatMode.one,
          2 => AudioServiceRepeatMode.all,
          _ => AudioServiceRepeatMode.none,
        },
        shuffleMode: music.shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (!_disposed && !controller.playing && !controller.loading) {
      await controller.toggle();
    }
  }

  @override
  Future<void> pause() => controller.pause();

  @override
  Future<void> stop() => controller.stop();

  @override
  Future<void> seek(Duration position) async {
    if (controller.canSeek) await controller.seek(position.inMilliseconds);
  }

  @override
  Future<void> skipToNext() => controller.next();

  @override
  Future<void> skipToPrevious() => controller.previous();

  @override
  Future<void> skipToQueueItem(int index) => controller.skipTo(index);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) =>
      _modes = _modes.then((_) async {
        final target = switch (mode) {
          AudioServiceRepeatMode.none => 0,
          AudioServiceRepeatMode.one => 1,
          AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => 2,
        };
        while (controller.repeat != target) {
          await controller.cycleRepeat();
        }
      });

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode mode) =>
      _modes = _modes.then((_) async {
        if (controller.shuffle != (mode != AudioServiceShuffleMode.none)) {
          await controller.toggleShuffle();
        }
      });

  @override
  Future<void> setSpeed(double speed) async => controller.setSpeed(speed);

  @override
  Future<void> onNotificationDeleted() => stop();

  @override
  Future<void> onTaskRemoved() async {
    if (!controller.playing && !controller.loading) {
      controller.closeTransport(controller.playbackRequest);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    controller.removeListener(_schedulePublish);
    controller.position.removeListener(_schedulePublish);
    await Future.wait([
      if (_interruptions != null) _interruptions!.cancel(),
      if (_noisy != null) _noisy!.cancel(),
    ]);
    await controller.stop();
    controller.dispose();
    await Future.wait([
      playbackState.close(),
      mediaItem.close(),
      queue.close(),
      queueTitle.close(),
      androidPlaybackInfo.close(),
      ratingStyle.close(),
      customEvent.close(),
      customState.close(),
    ]);
  }
}
