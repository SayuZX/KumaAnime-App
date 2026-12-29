import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:fvp/fvp.dart' as fvp;
import 'package:fvp/mdk.dart' show MediaInfo;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/audio/fx/ffmpegChainBuilder.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:video_player/video_player.dart';

class FvpWrapper implements VideoController {
  VideoPlayerController controller = VideoPlayerController.networkUrl(
    Uri.parse(""),
  );

  bool controllerInitialized = false;
  final _listeners = <VoidCallback>{};
  bool _disposed = false;
  BoxFit _fit = BoxFit.contain;
  VideoPlayerController? _pending;

  double _currentVolume = 1.0;
  bool _isMuted = false;
  String? _activeAudioDevice;
  int _audioSyncDelayMs = 0;
  String _avfilterChain = '';
  AudioStream? _selectedAudioTrack;
  Future<void>? _audioSettled;
  int _pauseGeneration = 0;
  Future<void> Function()? resumeAfterQualityChange;

  /// Audio rendition that has to be attached as an external media because the
  /// selected variant playlist carries no audio of its own.
  AudioStream? _pendingExternalAudio;

  /// Identifies the load this wrapper is currently serving. Any async work that
  /// finishes after a newer load started is discarded, so a slow episode/quality
  /// switch can no longer apply its audio to the stream that replaced it.
  int _loadGeneration = 0;

  /// Hardware-first decoder chain, matching the list registered in main().
  static const List<String> hardwareDecoders = [
    'MFT:d3d=11',
    'D3D11',
    'DXVA',
    'CUDA',
    'FFmpeg',
    'dav1d',
  ];

  /// Pure software chain, used once a hardware decoder has failed on a stream.
  static const List<String> softwareDecoders = ['FFmpeg', 'dav1d'];

  List<String> _videoDecoders = hardwareDecoders;

  /// Drops to software decoding for subsequent loads. Returns false when
  /// software decoding was already in use, so callers can stop retrying.
  bool fallbackToSoftwareDecoder() {
    if (identical(_videoDecoders, softwareDecoders)) return false;
    _videoDecoders = softwareDecoders;
    Logs.player.log(
      "[AUDIO] Hardware decoder failed; falling back to software decoding",
    );
    if (controllerInitialized) {
      try {
        controller.setVideoDecoders(softwareDecoders);
      } catch (e) {
        Logs.player.log(
          "[AUDIO] Could not switch decoders on the live player: $e",
        );
      }
    }
    return true;
  }

  /// Restores hardware decoding. Called when the anime changes so one bad
  /// stream does not permanently degrade playback for everything after it.
  void resetDecoders() {
    _videoDecoders = hardwareDecoders;
  }

  @override
  String? get activeMediaUrl {
    if (!controllerInitialized) return null;
    try {
      return controller.dataSource;
    } catch (_) {
      return null;
    }
  }

  @override
  int? get buffered {
    if (!controllerInitialized) return 0;
    try {
      return controller.value.buffered.lastOrNull?.end.inSeconds;
    } catch (_) {
      return 0;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    controllerInitialized = false;
    _pendingExternalAudio = null;
    _selectedAudioTrack = null;
    _loadGeneration++;
    _release(controller);
    if (_pending != null) _release(_pending!);
    _pending = null;
    _listeners.clear();
  }

  void _release(VideoPlayerController player) {
    for (final listener in _listeners) {
      player.removeListener(listener);
    }
    unawaited(
      player.dispose().catchError((Object error) {
        Logs.player.log('[PLAYER] Could not release desktop video: $error');
      }),
    );
  }

  @override
  int? get duration {
    if (!controllerInitialized) return 0;
    try {
      return controller.value.duration.inMilliseconds;
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget getWidget() {
    final size = controller.value.size;
    if (size.isEmpty) return const SizedBox.shrink();
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: _fit,
          child: SizedBox.fromSize(size: size, child: VideoPlayer(controller)),
        ),
      ),
    );
  }

  void setAudioDevice(String deviceIdOrName) {
    _activeAudioDevice = deviceIdOrName;
    if (controllerInitialized) {
      if (deviceIdOrName != 'default' && deviceIdOrName.isNotEmpty) {
        controller.setProperty("audio.device", deviceIdOrName);
      }
    }
  }

  void setAudioSyncDelay(int delayMs) {
    _audioSyncDelayMs = delayMs;
    if (controllerInitialized) {
      final sec = delayMs / 1000.0;
      controller.setProperty("audio-delay", "$sec");
    }
  }

  void setMute(bool mute) {
    _isMuted = mute;
    if (controllerInitialized) {
      controller.setVolume(mute ? 0.0 : _currentVolume);
    }
  }

  @override
  void applyAudioFx(AudioFxSettings settings) {
    final chain = buildAvfilterChain(settings);
    if (chain == _avfilterChain) return;
    _avfilterChain = chain;
    if (!controllerInitialized) return;
    try {
      controller.setProperty("audio.avfilter", chain);
    } catch (e) {
      Logs.player.log("[AUDIO] Failed to apply avfilter chain: $e");
    }
  }

  @override
  Future<void> initiateVideo(
    String url, {
    Map<String, String>? headers,
    bool offline = false,
  }) {
    return _loadVideo(url, headers: headers, offline: offline);
  }

  Future<void> _loadVideo(
    String url, {
    Map<String, String>? headers,
    bool offline = false,
    bool preserveAudio = false,
  }) async {
    if (url.trim().isEmpty) {
      throw ArgumentError("Cannot start playback: the stream URL is empty");
    }
    if (!offline && Uri.tryParse(url)?.hasAuthority != true) {
      throw ArgumentError('Cannot start playback: malformed stream URL');
    }

    if (_disposed) throw StateError('Player has been disposed');
    final generation = ++_loadGeneration;
    if (_pending != null) _release(_pending!);
    if (!preserveAudio) _pendingExternalAudio = null;

    final Map<String, String> finalHeaders = {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36',
      ...?headers,
    };
    if (url.contains('googlevideo.com') || url.contains('blogger.com')) {
      finalHeaders['Referer'] ??= 'https://www.blogger.com/';
    }

    final next = offline
        ? VideoPlayerController.file(File(url))
        : VideoPlayerController.networkUrl(
            Uri.parse(url),
            httpHeaders: finalHeaders,
          );

    _pending = next;
    try {
      await next.initialize().timeout(const Duration(seconds: 12));
    } catch (e) {
      if (generation != _loadGeneration) return;
      _pending = null;
      _release(next);
      Logs.player.log(
        '[PLAYER] Desktop initialization failed: ${e.runtimeType}',
      );

      // A hardware decoder that cannot handle this stream fails at init. Retry
      // once on the software chain before giving the stream up as unplayable.
      if (generation == _loadGeneration && fallbackToSoftwareDecoder()) {
        return _loadVideo(
          url,
          headers: headers,
          offline: offline,
          preserveAudio: preserveAudio,
        );
      }
      rethrow;
    }

    if (generation != _loadGeneration) return;
    _pending = null;
    _release(controller);
    controller = next;
    controllerInitialized = true;
    _selectedAudioTrack = null;
    if (!identical(_videoDecoders, hardwareDecoders)) {
      try {
        controller.setVideoDecoders(_videoDecoders);
      } catch (e) {
        Logs.player.log("[AUDIO] Could not apply decoder list: $e");
      }
    }

    for (final listener in _listeners) {
      next.addListener(listener);
    }

    // The variant may carry no audio of its own (demuxed HLS). Attach the
    // rendition chosen for this stream before playback starts.
    _attachPendingExternalAudio(generation);

    _audioSettled = _validateAudio(
      url: url,
      offline: offline,
      generation: generation,
    );
    await _applyAudioSettings();
  }

  /// Reads audio only after the native demuxer has settled.
  ///
  /// Track info is read only once playback has settled: `getMediaInfo()` hands
  /// back pointers into libmdk's own stream vectors, and reading them while a
  /// newly attached external source is still being demuxed dereferences an
  /// out-of-range iterator inside the native library.
  Future<void> _validateAudio({
    required String url,
    required bool offline,
    required int generation,
  }) async {
    await Future.delayed(const Duration(milliseconds: 1200));
    if (generation != _loadGeneration || !controllerInitialized) return;

    _audioSettled = null;
    _logAudioState(url: url, offline: offline, generation: generation);
  }

  /// Re-applies every audio setting this wrapper owns to the live player.
  Future<void> _applyAudioSettings() async {
    if (!controllerInitialized) return;
    final targetVolume = _isMuted ? 0.0 : _currentVolume;
    try {
      final player = controller;
      await player.setVolume(targetVolume);
      if (_disposed || !identical(player, controller)) return;
      if (_activeAudioDevice != null &&
          _activeAudioDevice != 'default' &&
          _activeAudioDevice!.isNotEmpty) {
        controller.setProperty("audio.device", _activeAudioDevice!);
      }
      if (_audioSyncDelayMs != 0) {
        controller.setProperty("audio-delay", "${_audioSyncDelayMs / 1000.0}");
      }
      controller.setProperty("audio.avfilter", _avfilterChain);
    } catch (e) {
      Logs.player.log("[AUDIO] Failed to apply audio settings: $e");
    }
  }

  void _attachPendingExternalAudio(int generation) {
    final audio = _pendingExternalAudio;
    if (audio == null || audio.url.isEmpty || !controllerInitialized) return;
    if (generation != _loadGeneration) return;

    try {
      // setActiveTracks() is deliberately NOT called here: mdk uses the first
      // track of an external source by default (Player.h), and selecting track 0
      // before the external pipeline has demuxed indexes an empty track vector,
      // which trips a native out-of-range assertion.
      controller.setExternalAudio(audio.url);
      Logs.player.log('[AUDIO] Attached external audio rendition');
    } catch (e) {
      Logs.player.log(
        '[AUDIO] Failed to attach external audio: ${e.runtimeType}',
      );
    }
  }

  @override
  bool? get isBuffering {
    if (!controllerInitialized) return false;
    try {
      return controller.value.isBuffering;
    } catch (_) {
      return false;
    }
  }

  @override
  bool? get isInitialized {
    if (!controllerInitialized) return false;
    try {
      return controller.value.isInitialized;
    } catch (_) {
      return false;
    }
  }

  @override
  bool? get isPlaying {
    if (!controllerInitialized) return false;
    try {
      return controller.value.isPlaying;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> pause() async {
    _pauseGeneration++;
    if (!controllerInitialized) return;
    try {
      await controller.pause();
    } catch (_) {}
  }

  @override
  Future<void> play() async {
    if (!controllerInitialized) return;
    final player = controller;
    await player.play();
    // MDK can reset renderer gain when it binds the audio output.
    if (!_disposed && identical(player, controller)) {
      await player.setVolume(_isMuted ? 0.0 : _currentVolume);
    }
  }

  @override
  int? get position {
    if (!controllerInitialized) return 0;
    try {
      return controller.value.position.inMilliseconds;
    } catch (_) {
      return 0;
    }
  }

  @override
  void addListener(VoidCallback cb) {
    if (!_disposed && _listeners.add(cb)) controller.addListener(cb);
  }

  @override
  void removeListener(VoidCallback cb) {
    if (_listeners.remove(cb)) controller.removeListener(cb);
  }

  @override
  Future<void> seekTo(Duration duration) async {
    if (controllerInitialized) await controller.seekTo(duration);
  }

  /// Queues separate HLS audio for the next variant load. No live switch is
  /// claimed: FVP's external-media setter has no completion acknowledgement.
  void setExternalAudioStream(AudioStream? aud) {
    _pendingExternalAudio = aud == null || aud.url.isEmpty ? null : aud;
  }

  void resetAudioState() {
    _pendingExternalAudio = null;
    _selectedAudioTrack = null;
  }

  @override
  AudioStream? get selectedAudioTrack => _selectedAudioTrack;

  @override
  Future<List<AudioStream>> getAudioTracks() async {
    // getMediaInfo describes the main source, not a newly attached external
    // demuxer. Never offer its indexes as if they selected external renditions.
    final generation = _loadGeneration;
    final settling = _audioSettled;
    if (settling != null) await settling;
    if (!controllerInitialized ||
        generation != _loadGeneration ||
        _pendingExternalAudio != null)
      return const [];
    final info = _readMediaInfo();
    final audio = info?.audio;
    if (audio == null) return const [];
    final active = controller.getActiveAudioTracks() ?? const <int>[];
    final tracks = <AudioStream>[];
    _selectedAudioTrack = null;
    for (var i = 0; i < audio.length; i++) {
      final stream = audio[i];
      final track = AudioStream(
        backendId: '$_loadGeneration:$i',
        groupId: stream.index.toString(),
        name: stream.metadata['title'] ?? '',
        url: '',
        language: stream.metadata['language'] ?? 'und',
        channels: stream.codec.channels > 0 ? '${stream.codec.channels}' : '',
      );
      tracks.add(track);
      if (active.contains(i)) _selectedAudioTrack = track;
    }
    return tracks;
  }

  @override
  Future<void> setAudioTrack(AudioStream aud) async {
    final generation = _loadGeneration;
    final tracks = await getAudioTracks();
    if (_disposed || generation != _loadGeneration)
      throw StateError('Playback source changed');
    final index = tracks.indexWhere(
      (track) => track.backendId == aud.backendId && aud.backendId != null,
    );
    if (index < 0) throw StateError('Audio track is no longer available');
    final previous = controller.getActiveAudioTracks() ?? const <int>[];
    try {
      controller.setAudioTracks([index]);
      if (controller.getActiveAudioTracks()?.contains(index) != true) {
        throw StateError('Audio track was not accepted');
      }
      _selectedAudioTrack = tracks[index];
    } catch (_) {
      controller.setAudioTracks(previous);
      rethrow;
    }
  }

  /// Reads media info defensively.
  ///
  /// The returned object borrows libmdk's internal stream vectors, so it is only
  /// safe to touch while a player is alive and not mid-reload. Callers must not
  /// hold on to the result.
  MediaInfo? _readMediaInfo() {
    if (!controllerInitialized) return null;
    try {
      if (!(controller.value.isInitialized)) return null;
      return controller.getMediaInfo();
    } catch (e) {
      Logs.player.log("[AUDIO] Could not read media info: $e");
      return null;
    }
  }

  /// Reports whether the loaded media actually exposes a decodable audio track.
  bool get hasAudioTrack {
    try {
      return _readMediaInfo()?.audio?.isNotEmpty ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Validates the audio chain and logs the full state of the pipeline.
  ///
  /// Returns true when the stream is playing with a usable audio track.
  bool _logAudioState({
    required String url,
    required bool offline,
    required int generation,
  }) {
    if (generation != _loadGeneration || !controllerInitialized) return false;
    try {
      return _buildAudioReport(url: url, offline: offline);
    } catch (e) {
      Logs.player.log('[AUDIO] Diagnostics unavailable: ${e.runtimeType}');
      return false;
    }
  }

  bool _buildAudioReport({required String url, required bool offline}) {
    final MediaInfo? info = _readMediaInfo();

    final audioTracks = info?.audio ?? const [];
    final videoTracks = info?.video ?? const [];
    final format = info?.format ?? _formatFromUrl(url);

    final buffer = StringBuffer()
      ..writeln("[AUDIO] ---- playback diagnostics ----")
      ..writeln("  source      : ${offline ? 'local file' : 'network'}")
      ..writeln("  format      : $format")
      ..writeln("  video tracks: ${videoTracks.length}")
      ..writeln(
        "  video codec : ${videoTracks.isEmpty ? 'none' : videoTracks.first.codec.codec}",
      )
      ..writeln("  audio tracks: ${audioTracks.length}")
      ..writeln("  decoders    : ${_videoDecoders.join(', ')}")
      ..writeln(
        "  audio device: ${_activeAudioDevice == null ? 'default' : 'selected'}",
      )
      ..writeln("  muted       : $_isMuted")
      ..writeln("  volume      : ${_isMuted ? 0.0 : _currentVolume}")
      ..writeln("  audio delay : ${_audioSyncDelayMs}ms")
      ..writeln(
        "  avfilter    : ${_avfilterChain.isEmpty ? 'none' : _avfilterChain}",
      );

    for (int i = 0; i < audioTracks.length; i++) {
      final a = audioTracks[i];
      buffer.writeln(
        "  track #$i     : codec=${a.codec.codec}, channels=${a.codec.channels}, ${a.codec.sampleRate}Hz",
      );
    }

    if (_pendingExternalAudio != null) {
      buffer.writeln('  external    : supplied');
    }

    final ok = audioTracks.isNotEmpty || _pendingExternalAudio != null;
    buffer.write(
      ok
          ? "  RESULT      : audio ready"
          : "  RESULT      : NO AUDIO TRACK FOUND",
    );
    Logs.player.log(buffer.toString());

    if (!ok) {
      Logs.player.log(
        "[AUDIO] Stream exposes no audio track and no external rendition was supplied. "
        "A different server is required for sound on this episode.",
      );
    }

    return ok;
  }

  String _formatFromUrl(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
    if (path.endsWith('.m3u8')) return 'HLS';
    if (path.endsWith('.mkv')) return 'MKV';
    if (path.endsWith('.mp4')) return 'MP4';
    if (path.endsWith('.webm')) return 'WEBM';
    return 'unknown';
  }

  @override
  void setFit(BoxFit fit) {
    _fit = fit;
  }

  @override
  Future<void> setPip(bool value) {
    throw Exception("PiP isn't supported natively on desktop.");
  }

  @override
  Future<void> setQuality(QualityStream qs) async {
    if (qs.url.isEmpty || qs.url == activeMediaUrl) return;

    final previous = controller;
    final currentPos = previous.value.position;
    final wasPlaying = previous.value.isPlaying;
    final speed = previous.value.playbackSpeed;
    final pauseGeneration = _pauseGeneration;
    await previous.pause();
    if (_disposed || !identical(controller, previous)) return;
    try {
      await _loadVideo(
        qs.url,
        headers: previous.httpHeaders,
        preserveAudio: true,
      );
    } catch (_) {
      if (!_disposed &&
          identical(controller, previous) &&
          wasPlaying &&
          pauseGeneration == _pauseGeneration)
        await (resumeAfterQualityChange ?? play)();
      rethrow;
    }
    if (!controllerInitialized || activeMediaUrl != qs.url) return;
    final next = controller;
    if (currentPos > Duration.zero) await next.seekTo(currentPos);
    if (_disposed || !identical(next, controller)) return;
    if (speed != 1) await next.setPlaybackSpeed(speed);
    if (wasPlaying &&
        !_disposed &&
        identical(next, controller) &&
        pauseGeneration == _pauseGeneration)
      await (resumeAfterQualityChange ?? play)();
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (controllerInitialized) await controller.setPlaybackSpeed(speed);
  }

  @override
  Future<void> setVolume(double volume) {
    _currentVolume = volume;
    if (controllerInitialized && !_isMuted) {
      return controller.setVolume(volume);
    }
    return Future.value();
  }

  @override
  double? get volume => _isMuted ? 0.0 : controller.value.volume;
}
