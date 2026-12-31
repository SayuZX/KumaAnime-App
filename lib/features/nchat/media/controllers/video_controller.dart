import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:media_kit_video/media_kit_video.dart' as video;

import '../repositories/video_positions.dart';
import '../services/video_source.dart';

/// The visible page owns the texture, all native subscriptions and one audio
/// lease. A decoder is never shared with a thumbnail or an offscreen page.
final class NChatVideoController {
  NChatVideoController({
    required this.source,
    required this.onFailure,
    required this.onPlaying,
    required this.onBusy,
    this.positions,
    this.positionId = '',
    this.software = false,
  }) {
    kit.MediaKit.ensureInitialized();
    final hardware =
        !software && (currentUserSettings?.hardwareAcceleration ?? true);
    player = kit.Player(
      configuration: kit.PlayerConfiguration(
        protocolWhitelist: source.isScheme('file')
            ? const ['file']
            : const ['https', 'tls', 'tcp'],
        bufferSize: (source.isScheme('file') ? 2 : 8) * 1024 * 1024,
      ),
    );
    surface = video.VideoController(
      player,
      configuration: video.VideoControllerConfiguration(
        enableHardwareAcceleration: hardware,
        hwdec: hardware ? null : 'no',
      ),
    );
    // VideoController waits for a post-frame callback. An already downloaded
    // file may finish resolving while Flutter is idle, with no frame pending.
    SchedulerBinding.instance.ensureVisualUpdate();
    _subscriptions.addAll([
      player.stream.playing.listen(_playing),
      player.stream.completed.listen((ended) {
        if (ended && ready && !_closed) unawaited(pause());
      }),
      player.stream.buffering.listen((value) {
        if (!ready || _closed) return;
        _stall?.cancel();
        if (value && player.state.playing) _stall = Timer(_timeout, _failed);
      }),
      player.stream.error.listen((_) {
        // media_kit also emits transient codec negotiation errors; let the
        // native fallback produce a frame before rejecting the attachment.
        if (!ready || _closed || player.state.completed) return;
        _decoderError?.cancel();
        final position = player.state.position;
        _decoderError = Timer(const Duration(seconds: 2), () {
          if (player.state.playing && player.state.position == position)
            _failed();
        });
      }),
      player.stream.log.listen((event) {
        if (event.level == 'fatal' &&
            (event.prefix == 'vo' || event.prefix.startsWith('vo/'))) {
          _failed();
        }
      }),
    ]);
  }

  static const _timeout = Duration(seconds: 12);
  static const skip = Duration(seconds: 10);
  final Uri source;
  final VoidCallback onFailure, onBusy;
  final ValueChanged<bool> onPlaying;
  final VideoPositions? positions;
  final String positionId;
  final bool software;
  late final kit.Player player;
  late final video.VideoController surface;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _aborted = Completer<void>();
  Timer? _stall, _decoderError, _checkpoint;
  AudioLease? _lease;
  Future<void>? _closing;
  bool ready = false;
  bool _visible = true;
  bool _closed = false;
  bool _acquiring = false;
  int _request = 0;

  static Duration seekTarget(
    Duration position,
    Duration delta,
    Duration total,
  ) => Duration(
    milliseconds: (position + delta).inMilliseconds.clamp(
      0,
      total.inMilliseconds,
    ),
  );

  void _failed() {
    if (_closed) return;
    if (!ready) {
      if (!_aborted.isCompleted) _aborted.complete();
    } else {
      onFailure();
    }
  }

  Future<void> initialize() async {
    await Future.any([_open(), _aborted.future]).timeout(_timeout);
    if (_closed) return;
    if (_aborted.isCompleted) throw const FormatException('video_output');
    ready = true;
  }

  Future<void> _open() async {
    await surface.platform.future;
    if (_closed) return;
    await openNChatVideo(player, kit.Media(source.toString()));
    if (_closed) return;
    await Future.wait([
      surface.waitUntilFirstFrameRendered,
      if ((player.state.width ?? 0) < 1)
        player.stream.width.firstWhere((w) => (w ?? 0) > 0),
      if ((player.state.height ?? 0) < 1)
        player.stream.height.firstWhere((h) => (h ?? 0) > 0),
      if (player.state.duration <= Duration.zero)
        player.stream.duration.firstWhere((d) => d > Duration.zero),
    ]);
    if (_closed) return;
    final saved = positions?.read(positionId, player.state.duration);
    if (saved != null && saved > Duration.zero) await player.seek(saved);
  }

  void _playing(bool playing) {
    if (_closed || !ready) return;
    _checkpoint?.cancel();
    if (playing && positions != null) {
      _checkpoint = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _remember(),
      );
    }
    if (!playing) _stall?.cancel();
    onPlaying(playing);
  }

  void _remember() {
    if (positions == null || !ready) return;
    final state = player.state;
    unawaited(
      positions!.save(
        positionId,
        state.completed ? Duration.zero : state.position,
        state.duration,
      ),
    );
  }

  void setVisible(bool visible) {
    if (_visible == visible || _closed) return;
    _visible = visible;
    if (!visible) unawaited(pause());
  }

  Future<void> play() async {
    if (_closed ||
        !ready ||
        !_visible ||
        _acquiring ||
        _lease?.isActive == true)
      return;
    _acquiring = true;
    final request = ++_request;
    bool current() => !_closed && _visible && request == _request;
    try {
      final stale = _lease;
      _lease = null;
      await stale?.release();
      if (!current()) return;
      final lease = await AudioSessionManager.instance.acquire(
        AudioUse.video,
        onInterrupt: () async {
          if (!_closed) await player.pause();
        },
        onResume: () async {
          if (current()) await player.play();
        },
      );
      if (!current() || lease == null || !lease.isActive) {
        await lease?.release();
        if (current() && lease == null) onBusy();
        return;
      }
      _lease = lease;
      await player.play();
    } on Exception {
      if (current()) _failed();
    } finally {
      _acquiring = false;
    }
  }

  Future<void> pause() async {
    if (_closed) return;
    ++_request;
    final lease = _lease;
    _lease = null;
    _remember();
    try {
      if (lease != null || player.state.playing) await player.pause();
    } on Exception {
      _failed();
    } finally {
      await lease?.release();
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    ++_request;
    if (!_aborted.isCompleted) _aborted.complete();
    _remember();
    _stall?.cancel();
    _decoderError?.cancel();
    _checkpoint?.cancel();
    final lease = _lease;
    _lease = null;
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    try {
      if (player.state.playing) await player.pause();
    } finally {
      try {
        await player.dispose();
      } finally {
        await lease?.release();
      }
    }
  }
}
