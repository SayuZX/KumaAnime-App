import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/commons/systemBars.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:media_kit_video/media_kit_video.dart' as video;

import '../content.dart';
import 'policy.dart';
import 'viewport.dart';

/// Owns one decoder and one texture across episode, provider and quality changes.
/// Loading and authorizing are separate: a decodable frame must not grant play.
interface class CatalogEngine implements NovaPlaybackEngine {
  CatalogEngine({AudioLease? callLease}) : _callLease = callLease {
    final accelerated = currentUserSettings?.hardwareAcceleration ?? true;
    final surface = Platform.isAndroid && accelerated;
    _controller = video.VideoController(
      _player,
      configuration: video.VideoControllerConfiguration(
        // MediaCodec can present straight to Android's Surface. No second EGL
        // context is needed for the video when Flutter owns the compositor.
        vo: surface ? 'mediacodec_embed' : null,
        hwdec: surface ? 'mediacodec' : null,
        enableHardwareAcceleration: accelerated,
      ),
    );
    _initialization = _configure();
    final streams = _player.stream;
    for (final events in <Stream<Object?>>[
      streams.position,
      streams.duration,
      streams.width,
      streams.playing,
      streams.buffering,
      streams.buffer,
      streams.completed,
      streams.rate,
      streams.volume,
    ]) {
      _subscriptions.add(events.listen(_sync));
    }
    _subscriptions.add(streams.error.listen(_failed));
    _subscriptions.add(
      streams.log.listen((event) {
        if (event.level == 'fatal' &&
            (event.prefix == 'vo' || event.prefix.startsWith('vo/'))) {
          _failed('unsupported video output');
        }
      }),
    );
    _subscriptions.add(
      streams.tracks.listen((tracks) {
        if (!_disposed && _authorized && !_player.state.completed)
          _updateVariants(tracks);
      }),
    );
    if (Platform.isAndroid && callLease == null) {
      _subscriptions.add(pipChanges.listen(_pipChanged));
    }
  }

  final AudioLease? _callLease;
  final viewport = CatalogViewport();
  final _player = kit.Player(
    configuration: const kit.PlayerConfiguration(
      protocolWhitelist: ['https', 'tls', 'tcp'],
    ),
  );
  late final video.VideoController _controller;
  late final Future<bool> _initialization;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _fit = ValueNotifier(NovaVideoFit.contain);
  final _errors = StreamController<ContentFailure>.broadcast();
  final _clock = Stopwatch()..start();
  final adaptive = AdaptiveQuality();
  final tracks = ValueNotifier(const kit.Tracks());
  final audio = ValueNotifier(kit.AudioTrack.auto());
  @override
  final ValueNotifier<NovaPlaybackSnapshot> snapshot = ValueNotifier(
    const NovaPlaybackSnapshot(),
  );
  @override
  String get engineName => 'media_kit';
  @override
  bool supportsPip = false;
  bool automatic = true;
  bool _disposed = false,
      _authorized = false,
      _offline = false,
      _pipArmed = false;
  bool backgroundEnabled = false;
  ContentSource? _source;
  Completer<String?>? _opening;
  Timer? _expiry, _sample;
  Duration? _bufferingSince;
  kit.AudioTrack? _preferredAudio;
  int _audioGeneration = 0, _qualityGeneration = 0;
  int? get preferredHeight => int.tryParse(
    (currentUserSettings?.preferredQuality ?? '').replaceFirst('p', ''),
  );
  Stream<ContentFailure> get errors => _errors.stream;
  Stream<List<String>> get embedded => _player.stream.subtitle;
  Duration get duration => _player.state.duration;
  bool get allowBackground => _source?.background == true && backgroundEnabled;
  bool get ready => _authorized && !_disposed;
  bool get canPlay {
    final state = WidgetsBinding.instance.lifecycleState;
    return ready &&
        (allowBackground ||
            snapshot.value.isPip ||
            state != AppLifecycleState.paused &&
                state != AppLifecycleState.hidden) &&
        (_callLease == null
            ? !AudioSessionManager.instance.inCall &&
                MediaAudioCoordinator.instance.activeOwner == MediaAudioOwner.video
            : _callLease.use == AudioUse.call && _callLease.isActive);
  }

  Future<bool> _configure() async {
    try {
      await _controller.platform.future;
      if (_disposed) return false;
      final platform = _player.platform;
      if (platform is kit.NativePlayer) {
        await Future.wait([
          platform.setProperty('cache-on-disk', 'no'),
          platform.setProperty(
            'user-agent',
            'NovaContent/1.0 (https://github.com/SayuZX/KumaAnime-App)',
          ),
          platform.setProperty('sub-auto', 'no'),
          platform.setProperty('audio-file-auto', 'no'),
          platform.setProperty('ytdl', 'no'),
          platform.setProperty('network-timeout', '15'),
          platform.setProperty(
            'demuxer-readahead-secs',
            '${(currentUserSettings?.bufferSizeMs ?? 120000).clamp(30000, 300000) ~/ 1000}',
          ),
          platform.setProperty(
            'audio-delay',
            '${(currentUserSettings?.audioSyncDelay ?? 0) / 1000}',
          ),
        ]);
      }
      if (_disposed) return false;
      await setVolume(
        currentUserSettings?.isMuted == true
            ? 0
            : currentUserSettings?.audioVolume ?? 1,
      );
      if (_callLease != null) return true;
      supportsPip = Platform.isWindows || Platform.isLinux;
      if (Platform.isAndroid) {
        try {
          supportsPip =
              await const MethodChannel('kumaanime.app/utils')
                  .invokeMethod<bool>('supportsPip') ==
              true;
        } on PlatformException {
          supportsPip = false;
        } on MissingPluginException {
          supportsPip = false;
        }
      }
      return true;
    } on UnsupportedError {
      return false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> prepare(ContentSource source, NovaMediaSource media) async {
    _source = source;
    _offline = media.offline;
    await load(media);
  }

  @override
  Future<void> load(NovaMediaSource source) async {
    final entry = _source;
    if (_disposed ||
        entry == null ||
        source.url != entry.url ||
        _offline != source.offline)
      throw const ContentFailure('invalid');
    final rejection = sourceRejection(entry, offline: _offline);
    if (rejection != null) throw ContentFailure(rejection);
    if (!await _initialization.timeout(const Duration(seconds: 15)))
      throw const ContentFailure('format');
    if (_disposed || !identical(_source, entry))
      throw const ContentFailure('cancelled');
    _authorized = false;
    _expiry?.cancel();
    _sample?.cancel();
    _bufferingSince = null;
    _autoPip(false);
    snapshot.value = NovaPlaybackSnapshot(
      status: NovaPlaybackStatus.loading,
      fit: _fit.value,
      isPip: snapshot.value.isPip,
    );
    final opening = _opening = Completer<String?>();
    try {
      final native = _player.platform;
      if (native is kit.NativePlayer) {
        final protocols = _offline ? 'file' : 'https,tls,tcp';
        // Commons serves MPDs as application/xml. Do not rely on MIME probing
        // or carry the forced demuxer into a subsequent direct-file fallback.
        final format = entry.format.toLowerCase();
        await native.setProperty(
          'demuxer-lavf-format',
          format == 'dash' ? 'dash' : '',
        );
        if (_disposed) throw const ContentFailure('cancelled');
        await native.setProperty(
          'demuxer-lavf-o',
          '${format == 'hls' ? 'seg_max_retry=2,' : ''}protocol_whitelist=[$protocols]',
        );
        if (_disposed) throw const ContentFailure('cancelled');
        await native.setProperty('vid', 'auto');
        if (_disposed) throw const ContentFailure('cancelled');
        await native.setProperty('aid', 'auto');
        if (_disposed || !identical(_source, entry))
          throw const ContentFailure('cancelled');
      }
      await _player
          .open(kit.Media(source.url), play: false)
          .timeout(const Duration(seconds: 15));
      final failure = await opening.future.timeout(const Duration(seconds: 20));
      if (failure != null) throw ContentFailure(failure);
      if (_disposed) throw const ContentFailure('cancelled');
      await _player.setSubtitleTrack(kit.SubtitleTrack.no());
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  Future<void> authorize(Duration start) async {
    final source = _source!;
    final rejection = sourceRejection(source, offline: _offline);
    if (rejection != null) throw ContentFailure(rejection);
    if (start > Duration.zero) await _player.seek(start);
    if (_disposed || !identical(_source, source)) return;
    if (source.expired) throw const ContentFailure('expired');
    automatic = true;
    _authorized = true;
    _updateVariants(_player.state.tracks, initial: true);
    _scheduleExpiry();
    _sync(null);
  }

  void _scheduleExpiry() {
    final source = _source!;
    final expires = [if (_offline) ?source.offlineExpiresAt, ?source.expiresAt]
      ..sort();
    if (expires.isEmpty) return;
    final left = expires.first.difference(DateTime.now());
    const day = Duration(days: 1);
    _expiry = Timer(left > day ? day : left, () {
      if (!ready) return;
      if (expires.first.isAfter(DateTime.now())) {
        _scheduleExpiry();
        return;
      }
      _interrupt('expired');
    });
  }

  void _updateVariants(kit.Tracks next, {bool initial = false}) {
    if (!initial && tracks.value == next) return;
    tracks.value = next;
    if (initial) {
      audio.value = kit.AudioTrack.auto();
      final previous = _preferredAudio;
      if (previous != null) {
        final prior = matchingAudioTrack(previous, next.audio);
        if (prior != null) unawaited(_restoreAudio(prior));
      }
    }
    _sample?.cancel();
    adaptive.reset(
      adaptiveSource(_source!) ? next.video : const [],
      preferredHeight: preferredHeight,
    );
    if (adaptive.variants.length < 2) return;
    if (automatic) unawaited(_player.setVideoTrack(adaptive.current!));
    _sample = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!ready || !automatic || !_player.state.playing) return;
      final state = _player.state;
      final now = _clock.elapsed;
      final stalled =
          _bufferingSince != null &&
          now - _bufferingSince! >= const Duration(seconds: 2);
      final track = adaptive.sample(
        now: now,
        ahead: state.buffer - state.position,
        stalled: stalled,
      );
      if (track != null) unawaited(_player.setVideoTrack(track));
    });
  }

  void _sync(Object? _) {
    if (_disposed) return;
    final s = _player.state;
    final opening = _opening;
    if (opening != null &&
        !opening.isCompleted &&
        (s.width ?? 0) > 0 &&
        s.duration > Duration.zero)
      opening.complete(null);
    if (!_authorized) return;
    final old = snapshot.value;
    if (s.completed &&
        s.duration - s.position > const Duration(seconds: 3) &&
        s.duration - old.position > const Duration(seconds: 3)) {
      _interrupt('unavailable');
      return;
    }
    final status = s.completed
        ? NovaPlaybackStatus.completed
        : !s.playing
        ? NovaPlaybackStatus.paused
        : s.buffering
        ? NovaPlaybackStatus.buffering
        : NovaPlaybackStatus.playing;
    if (status == NovaPlaybackStatus.buffering) {
      _bufferingSince ??= _clock.elapsed;
    } else {
      _bufferingSince = null;
    }
    if (status != old.status)
      _autoPip(
        s.playing && (currentUserSettings?.enablePipOnMinimize ?? false),
      );
    final position = s.completed ? s.duration : s.position;
    if (old.status == status &&
        old.position == position &&
        old.duration == s.duration &&
        old.buffered == s.buffer &&
        old.volume == s.volume / 100 &&
        old.speed == s.rate &&
        old.fit == _fit.value)
      return;
    snapshot.value = NovaPlaybackSnapshot(
      status: status,
      position: position,
      duration: s.duration,
      buffered: s.buffer,
      isInitialized: true,
      isPip: old.isPip,
      fit: _fit.value,
      volume: s.volume / 100,
      speed: s.rate,
    );
  }

  void _failed(String message) {
    if (_disposed || message.toLowerCase().contains('subtitle')) return;
    final code = switch (message.toLowerCase()) {
      final s when s.contains('451') || s.contains('geo-block') => 'region',
      final s when s.contains('403') || s.contains('401') => 'expired',
      final s when s.contains('503') || s.contains('maintenance') =>
        'maintenance',
      final s when s.contains('timeout') || s.contains('timed out') =>
        'deadline-exceeded',
      final s
          when s.contains('unsupported') ||
              s.contains('no video') ||
              s.contains('format') =>
        'format',
      _ => 'unavailable',
    };
    final opening = _opening;
    if (opening != null && !opening.isCompleted) {
      opening.complete(code);
    } else if (ready && !_player.state.completed) {
      _interrupt(code);
    }
  }

  void _interrupt(String code) {
    if (!ready) return;
    _authorized = false;
    _autoPip(false);
    unawaited(_player.pause());
    _errors.add(ContentFailure(code));
  }

  void _autoPip(bool enabled) {
    if (!Platform.isAndroid || !supportsPip || enabled == _pipArmed) return;
    _pipArmed = enabled;
    unawaited(setPipAutoEnterEnabled(enabled));
  }

  void _pipChanged(bool enabled) {
    if (!_disposed && enabled != snapshot.value.isPip)
      snapshot.value = snapshot.value.copyWith(isPip: enabled);
  }

  @override
  Future<void> setPip(bool enabled) async {
    if (!ready || !supportsPip) throw const ContentFailure('pip');
    if (desktopPlayer) {
      await viewport.setDesktopPip(enabled);
      _pipChanged(enabled);
    } else if (!enabled || !await enterPip()) {
      throw const ContentFailure('pip');
    }
  }

  @override
  Future<void> play() async {
    if (!canPlay) return;
    if (sourceRejection(_source!, offline: _offline) != null) {
      _interrupt('expired');
      return;
    }
    await _player.play();
  }

  @override
  Future<void> pause() async {
    if (!_disposed && _player.state.playing) await _player.pause();
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (ready) await _player.seek(position);
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (ready) await _player.setRate(speed);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (!_disposed) await _player.setVolume(volume.clamp(0.0, 1.0) * 100);
  }

  @override
  Future<void> setFit(NovaVideoFit fit) async {
    if (_disposed) return;
    _fit.value = fit;
    _sync(null);
  }

  @override
  Future<void> setQuality(NovaQualityOption option) async {
    if (!ready) return;
    final variant = option.isAuto
        ? adaptive.current ?? kit.VideoTrack.auto()
        : adaptive.variants.where((track) => track.id == option.id).firstOrNull;
    if (variant == null) throw const ContentFailure('invalid');
    final generation = ++_qualityGeneration;
    await _player.setVideoTrack(variant);
    if (ready && generation == _qualityGeneration) automatic = option.isAuto;
  }

  Future<void> _restoreAudio(kit.AudioTrack track) async {
    try {
      await selectAudio(track);
    } on Exception catch (error) {
      debugPrint('[PLAYER] Audio restoration failed: ${error.runtimeType}');
    }
  }

  Future<void> selectAudio(kit.AudioTrack track) async {
    if (!ready) return;
    if (track.id != 'auto' && !tracks.value.audio.contains(track)) {
      throw const ContentFailure('invalid');
    }
    final generation = ++_audioGeneration;
    await _player.setAudioTrack(track);
    if (!ready || generation != _audioGeneration) return;
    _preferredAudio = track.id == 'auto' ? null : track;
    audio.value = track;
  }

  Future<void> selectEmbedded(String? id) async {
    if (!ready) return;
    final track = id == null
        ? kit.SubtitleTrack.no()
        : tracks.value.subtitle.where((track) => track.id == id).firstOrNull;
    if (track == null) throw const ContentFailure('invalid');
    await _player.setSubtitleTrack(track);
  }

  Future<void> setSubtitleOffset(double offset) async {
    final platform = _player.platform;
    if (ready && platform is kit.NativePlayer)
      await platform.setProperty('sub-delay', '${-offset}');
  }

  Future<void> unload() async {
    if (_disposed) return;
    ++_audioGeneration;
    ++_qualityGeneration;
    _authorized = false;
    _expiry?.cancel();
    _sample?.cancel();
    _autoPip(false);
    snapshot.value = NovaPlaybackSnapshot(
      isPip: snapshot.value.isPip,
      fit: _fit.value,
    );
    final loaded = _source != null;
    _source = null;
    if (loaded) {
      final opening = _opening;
      if (opening != null && !opening.isCompleted)
        opening.complete('cancelled');
      await _player.stop();
    }
  }

  @override
  Widget buildVideoSurface(BuildContext context) => ValueListenableBuilder(
    valueListenable: _fit,
    builder: (_, fit, _) => video.Video(
      controller: _controller,
      fit: fit.boxFit,
      controls: null,
      wakelock: false,
      pauseUponEnteringBackgroundMode: false,
      subtitleViewConfiguration: const video.SubtitleViewConfiguration(
        visible: false,
      ),
    ),
  );

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _autoPip(false);
    _expiry?.cancel();
    _sample?.cancel();
    if (_opening?.isCompleted == false) _opening!.complete('cancelled');
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_errors.close());
    audio.dispose();
    tracks.dispose();
    snapshot.dispose();
    _fit.dispose();
    await _player.dispose();
  }
}
