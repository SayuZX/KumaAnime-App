import 'dart:async';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/audio/fx/androidFxChannel.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart';
import 'package:better_player/better_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';

class BetterPlayerWrapper implements VideoController {
  final _backend = ValueNotifier(BetterPlayerController(_config));
  BetterPlayerController get controller => _backend.value;
  ValueChanged<BetterPlayerEvent>? onEvent;

  BetterPlayerWrapper() {
    controller.addEventsListener(_onPlayerEvent);
  }

  final _listeners = <VoidCallback>{};
  GlobalKey _key = GlobalKey();
  BoxFit? _fit;

  AudioFxSettings? _pendingFx;
  int? _fxSessionId;
  int _fxAttachGeneration = 0;
  Timer? _fxTimer;
  bool? _playerFxAvailable;
  int _playerStatusGeneration = 0;
  bool _disposed = false;
  bool _loading = false;
  int _loadGeneration = 0;
  int _playGeneration = 0;
  AudioStream? _selectedAudioTrack;
  int _aspectGeneration = 0;
  VoidCallback? _aspectListener;
  double? _appliedRatio;

  static final _config = BetterPlayerConfiguration(
    aspectRatio: 16 / 9,
    fit: BoxFit.contain,
    expandToFill: true,
    autoPlay: false,
    handleLifecycle: false,
    errorBuilder: (context, _) => Center(
      child: Text(
        AppLocalizations.of(context).watchPlaybackFailed,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white),
      ),
    ),
    autoDispose: false,
    controlsConfiguration: BetterPlayerControlsConfiguration(
      showControls: false,
    ),
  );

  @override
  Future<void> initiateVideo(
    String url, {
    Map<String, String>? headers,
    bool offline = false,
  }) async {
    if (_disposed) throw StateError('Player has been disposed');
    final generation = ++_loadGeneration;
    _loading = true;
    _fxAttachGeneration++;
    _playerStatusGeneration++;
    _fxTimer?.cancel();
    _fxSessionId = null;
    _playerFxAvailable = null;
    _selectedAudioTrack = null;
    await AndroidFxChannel.detach();
    if (_disposed || generation != _loadGeneration) return;
    _detachAspectListener();
    _appliedRatio = null;
    // The fork shares one init completer and event stream across source swaps.
    // Isolate each load so a timed-out texture cannot complete its successor.
    if (controller.videoPlayerController != null) {
      final old = controller;
      old.removeEventsListener(_onPlayerEvent);
      for (final listener in _listeners) {
        old.videoPlayerController?.removeListener(listener);
      }
      _key = GlobalKey();
      final next = BetterPlayerController(_config)
        ..addEventsListener(_onPlayerEvent);
      if (_fit != null) next.setOverriddenFit(_fit!);
      _backend.value = next;
      old.dispose(forceDispose: true);
    }
    final mergedHeaders = offline
        ? null
        : <String, String>{
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
            if (url.contains('googlevideo.com') || url.contains('blogger.com'))
              'Referer': 'https://www.blogger.com/',
            ...?headers,
          };
    final ds = offline
        ? BetterPlayerDataSource(
            BetterPlayerDataSourceType.file,
            url,
            useAsmsAudioTracks: false,
          )
        : await dataSourceConfig(url, headers: mergedHeaders);
    if (_disposed || generation != _loadGeneration) return;
    final setup = controller.setupDataSource(ds);
    for (final listener in _listeners) {
      controller.videoPlayerController?.addListener(listener);
    }
    await setup;
    if (_disposed || generation != _loadGeneration) return;
    _loading = false;
    final settings = _pendingFx;
    if (settings != null) unawaited(_applyPlayerFx(settings));
    _watchRealAspectRatio();
  }

  /// The player config declares a 16:9 frame so an unloaded player still has a
  /// sensible shape. Once the media reports its true pixel size — at init or
  /// later via the sizeChanged event (VOE and other sources report -1×-1 or a
  /// placeholder first) — apply the real ratio so wide films fill the frame
  /// instead of being boxed to 16:9 and letterboxed a second time.
  void _watchRealAspectRatio() {
    final generation = ++_aspectGeneration;
    final video = controller.videoPlayerController;
    if (video == null) return;

    void apply() {
      if (generation != _aspectGeneration) return;
      final size = video.value.size;
      if (size == null || size.width <= 0 || size.height <= 0) return;
      final ratio = size.width / size.height;
      if (!ratio.isFinite || ratio < 0.1) return;
      if (_appliedRatio == ratio) return;
      _appliedRatio = ratio;
      Logs.player.log(
        '[PLAYER] size=${size.width.toInt()}x${size.height.toInt()} ratio=${ratio.toStringAsFixed(3)}',
      );
      controller.setOverriddenAspectRatio(ratio);
    }

    _aspectListener = apply;
    video.addListener(apply);
    apply();
  }

  void _detachAspectListener() {
    final cb = _aspectListener;
    if (cb != null) {
      try {
        controller.videoPlayerController?.removeListener(cb);
      } catch (_) {}
      _aspectListener = null;
    }
  }

  void _startFxWatch() {
    if (_disposed ||
        _playerFxAvailable != false ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android)
      return;
    _fxTimer?.cancel();
    final generation = ++_fxAttachGeneration;
    unawaited(_checkFxSession(generation, 0));
  }

  Future<void> _checkFxSession(int generation, int attempt) async {
    if (_disposed || generation != _fxAttachGeneration) return;
    int sessionId = 0;
    try {
      sessionId = await controller.getAudioSessionId();
    } catch (e) {
      Logs.player.log('[FX] Audio session lookup failed: $e');
    }
    if (_disposed || generation != _fxAttachGeneration) return;
    if (_fxSessionId != sessionId) {
      _fxSessionId = null;
      await AndroidFxChannel.detach();
      if (_disposed || generation != _fxAttachGeneration) return;
      if (sessionId > 0) {
        final attached = await AndroidFxChannel.attach(sessionId);
        if (_disposed || generation != _fxAttachGeneration) return;
        if (attached) {
          _fxSessionId = sessionId;
          final settings = _pendingFx;
          if (settings != null) await AndroidFxChannel.applyFx(settings);
        }
      }
    }
    if (_disposed || generation != _fxAttachGeneration) return;
    if (_fxSessionId != null) {
      // Session attached; re-watch only when a new source starts.
      return;
    }
    if (attempt >= 9) {
      AndroidFxChannel.notifyUnavailable('No usable playback audio session');
      return;
    }
    _fxTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_checkFxSession(generation, attempt + 1)),
    );
  }

  @override
  void applyAudioFx(AudioFxSettings settings) {
    if (_disposed) return;
    _pendingFx = settings;
    if (controller.videoPlayerController == null) return;
    if (_playerFxAvailable == false) {
      if (_fxSessionId != null) {
        unawaited(AndroidFxChannel.applyFx(settings));
      } else {
        _startFxWatch();
      }
      return;
    }
    unawaited(_applyPlayerFx(settings));
  }

  Future<void> _applyPlayerFx(AudioFxSettings settings) async {
    final loadGeneration = _loadGeneration;
    try {
      final status = await controller.applyAudioFx(
        AndroidFxChannel.arguments(settings),
      );
      if (_disposed ||
          loadGeneration != _loadGeneration ||
          !identical(settings, _pendingFx) ||
          status.isEmpty)
        return;
      if (status['mode'] == 'idle') {
        _playerFxAvailable = false;
        AndroidFxChannel.publishPlayerStatus(status);
        _startFxWatch();
      } else {
        _onPlayerFxStatus(status);
      }
    } catch (error) {
      if (_disposed ||
          loadGeneration != _loadGeneration ||
          !identical(settings, _pendingFx))
        return;
      _playerFxAvailable = false;
      Logs.player.log('[FX] PCM backend unavailable: $error');
      _startFxWatch();
    }
  }

  void _onPlayerEvent(BetterPlayerEvent event) {
    if (_disposed) return;
    onEvent?.call(event);
    if (event.betterPlayerEventType != BetterPlayerEventType.audioFxChanged) {
      return;
    }
    final status = event.parameters;
    if (status == null) return;
    final settings = _pendingFx;
    if (status['available'] == true &&
        _playerFxAvailable == false &&
        settings != null) {
      unawaited(_applyPlayerFx(settings));
      return;
    }
    _onPlayerFxStatus(status);
  }

  void _onPlayerFxStatus(Map<dynamic, dynamic> status) {
    if (_disposed) return;
    if (status['available'] == true) {
      _usePlayerFx(status);
      return;
    }
    if (status['mode'] == 'idle') {
      _playerFxAvailable = false;
      AndroidFxChannel.publishPlayerStatus(status);
      _startFxWatch();
      return;
    }
    _playerFxAvailable = false;
    AndroidFxChannel.publishPlayerStatus(status);
    _startFxWatch();
  }

  void _usePlayerFx(Map<dynamic, dynamic> status) {
    _playerFxAvailable = true;
    _fxTimer?.cancel();
    _fxSessionId = null;
    _fxAttachGeneration++;
    final generation = ++_playerStatusGeneration;
    unawaited(() async {
      await AndroidFxChannel.detach();
      if (_disposed || generation != _playerStatusGeneration) return;
      AndroidFxChannel.publishPlayerStatus(status);
    }());
  }

  @override
  bool? get isBuffering {
    try {
      if (!(controller.isVideoInitialized() ?? false)) return false;
      return controller.isBuffering();
    } catch (_) {
      return false;
    }
  }

  @override
  bool? get isPlaying {
    try {
      if (!(controller.isVideoInitialized() ?? false)) return false;
      return controller.isPlaying();
    } catch (_) {
      return false;
    }
  }

  @override
  int? get position =>
      controller.videoPlayerController?.value.position.inMilliseconds;

  @override
  int? get duration =>
      controller.videoPlayerController?.value.duration?.inMilliseconds;

  @override
  int? get buffered => controller
      .videoPlayerController
      ?.value
      .buffered
      .lastOrNull
      ?.end
      .inSeconds;

  @override
  double? get volume => controller.videoPlayerController?.value.volume;

  @override
  String? get activeMediaUrl => controller.betterPlayerDataSource?.url;

  @override
  bool get isInitialized =>
      !_disposed &&
      !_loading &&
      controller.videoPlayerController?.value.initialized == true;

  @override
  Future<void> pause() async {
    _playGeneration++;
    if (_disposed || controller.videoPlayerController == null) return;
    await controller.pause();
  }

  @override
  Future<void> play() async {
    if (!isInitialized) return;
    final player = controller;
    final generation = ++_playGeneration;
    if ((duration ?? 0) > 0 && (position ?? 0) >= duration!) {
      await player.seekTo(Duration.zero);
      if (!isInitialized ||
          !identical(player, controller) ||
          generation != _playGeneration)
        return;
    }
    await player.play();
    if (_disposed || !identical(player, controller)) return;
    if (_playerFxAvailable == false && _fxSessionId == null) _startFxWatch();
  }

  @override
  Future<void> seekTo(Duration duration) async {
    if (isInitialized) await controller.seekTo(duration);
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (isInitialized) await controller.setSpeed(speed);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _loadGeneration++;
    _fxTimer?.cancel();
    controller.removeEventsListener(_onPlayerEvent);
    _pendingFx = null;
    _selectedAudioTrack = null;
    _fxAttachGeneration++;
    _aspectGeneration++;
    _detachAspectListener();
    _fxSessionId = null;
    unawaited(AndroidFxChannel.detach());
    onEvent = null;
    for (final cb in _listeners) {
      controller.videoPlayerController?.removeListener(cb);
    }
    _listeners.clear();
    controller.dispose(forceDispose: true);
    _backend.dispose();
  }

  @override
  Widget getWidget() {
    return ValueListenableBuilder<BetterPlayerController>(
      valueListenable: _backend,
      builder: (_, player, _) => BetterPlayer(controller: player, key: _key),
    );
  }

  @override
  void addListener(VoidCallback cb) {
    if (!_disposed && _listeners.add(cb)) {
      controller.videoPlayerController?.addListener(cb);
    }
  }

  @override
  void setFit(BoxFit fit) {
    _fit = fit;
    controller.setOverriddenFit(fit);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (isInitialized) await controller.setVolume(volume);
  }

  @override
  void removeListener(VoidCallback cb) {
    if (_listeners.remove(cb))
      controller.videoPlayerController?.removeListener(cb);
  }

  @override
  Future<void> setPip(bool value) async {
    if (!isInitialized) return;
    if (value) {
      final player = controller;
      if (!await player.isPictureInPictureSupported()) {
        throw UnsupportedError('Picture in picture is unavailable');
      }
      if (_disposed || !identical(player, controller)) return;
      await player.enablePictureInPicture(_key);
    } else {
      await controller.disablePictureInPicture();
    }
  }

  @override
  AudioStream? get selectedAudioTrack => _selectedAudioTrack;

  @override
  Future<List<AudioStream>> getAudioTracks() async {
    if (_disposed ||
        _loading ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        controller.videoPlayerController?.value.initialized != true)
      return const [];
    final generation = _loadGeneration;
    final response = await controller.videoPlayerController!.getAudioTracks();
    if (_disposed || generation != _loadGeneration) return const [];
    final tracks = <AudioStream>[];
    final previousId = _selectedAudioTrack?.backendId;
    AudioStream? matchedSelected;
    for (final value in response) {
      final row = Map<String, dynamic>.from(value);
      final id = (row['id'] ?? row['index'])?.toString() ?? '';
      final track = AudioStream(
        backendId: id,
        groupId:
            row['groupId'] as String? ?? row['groupIndex']?.toString() ?? '',
        name: row['name'] as String? ?? row['label'] as String? ?? '',
        url: '',
        language: row['language'] as String? ?? 'und',
        channels:
            row['channels'] as String? ?? row['channelCount']?.toString() ?? '',
      );
      tracks.add(track);
      if (row['selected'] == true) {
        matchedSelected = track;
      } else if (matchedSelected == null &&
          previousId != null &&
          id == previousId) {
        matchedSelected = track;
      }
    }
    _selectedAudioTrack =
        matchedSelected ?? (tracks.isNotEmpty ? tracks.first : null);
    return tracks;
  }

  @override
  Future<void> setAudioTrack(AudioStream aud) async {
    final generation = _loadGeneration;
    final tracks = await getAudioTracks();
    if (_disposed ||
        _loading ||
        generation != _loadGeneration ||
        aud.backendId == null ||
        !tracks.any((track) => track.backendId == aud.backendId)) {
      throw StateError('Audio track is no longer available');
    }
    await controller.videoPlayerController!.setAudioTrack(
      aud.name.isNotEmpty ? aud.name : null,
      int.tryParse(aud.backendId!),
    );
    if (_disposed || generation != _loadGeneration)
      throw StateError('Playback source changed');
    _selectedAudioTrack = aud;
    await getAudioTracks();
    if (_playerFxAvailable == false) _startFxWatch();
  }

  @override
  Future<void> setQuality(QualityStream qs) async {
    if (!isInitialized || qs.url == activeMediaUrl) return;
    // The fork parses its ASMS tracks asynchronously, often after initialization.
    // Use the selected master variant directly rather than silently choosing auto.
    final dimensions = RegExp(r'(\d+)\s*[xX]\s*(\d+)')
        .firstMatch(qs.resolution);
    if (dimensions == null) return;
    final width = int.parse(dimensions[1]!);
    final height = int.parse(dimensions[2]!);
    final generation = _loadGeneration;
    await controller.videoPlayerController!.setTrackParameters(
      width,
      height,
      qs.bandwidth ?? 0,
    );
    if (!_disposed &&
        generation == _loadGeneration &&
        _playerFxAvailable == false) {
      _startFxWatch();
    }
  }
}
