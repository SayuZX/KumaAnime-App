import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/core/commons/systemBars.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/models/widgets/appWrapper.dart';
import 'package:material_ui/material_ui.dart';

import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

/// Handle the core player stuff
class PlayerProvider extends ChangeNotifier {
  final VideoController _controller;

  bool _isOffline;
  bool _disposed = false;
  bool _playbackFailed = false;
  bool _autoNextCancelled = false;
  bool _fullscreen = false;
  bool _requestingPip = false;
  Future<void> Function()? _play;
  int? _pendingSeekMs;
  int _seekGeneration = 0;
  bool _changingQuality = false;
  Future<void> Function(int)? _changeEpisode;
  Future<void> Function(VideoStream)? _changeServer;
  Future<void> Function()? _retry;
  VoidCallback? _onQualitySettled;

  bool get playbackFailed => _playbackFailed;
  bool get autoNextCancelled => _autoNextCancelled;
  bool get fullscreen => _fullscreen;
  bool get changingQuality => _changingQuality;

  void bindPlayback({
    required bool offline,
    required Future<void> Function() play,
    required Future<void> Function(int) changeEpisode,
    required Future<void> Function(VideoStream) changeServer,
    required Future<void> Function() retry,
    required VoidCallback onQualitySettled,
  }) {
    _isOffline = offline;
    _play = play;
    final backend = _controller;
    if (backend is FvpWrapper) backend.resumeAfterQualityChange = play;
    _changeEpisode = changeEpisode;
    _changeServer = changeServer;
    _retry = retry;
    _onQualitySettled = onQualitySettled;
  }

  void unbindPlayback() {
    _audioGeneration++;
    _play = null;
    final backend = _controller;
    if (backend is FvpWrapper) backend.resumeAfterQualityChange = null;
    _seekGeneration++;
    _pendingSeekMs = null;
    _changeEpisode = null;
    _changeServer = null;
    _retry = null;
    _onQualitySettled = null;
  }

  Future<void> play() async {
    if (!_disposed && !_playbackFailed) await _play?.call();
  }

  Future<void> togglePlayback() =>
      _controller.isPlaying == true ? _controller.pause() : play();

  Future<void> changeEpisode(int index) async {
    await _changeEpisode?.call(index);
  }

  Future<void> changeServer(VideoStream stream) async {
    await _changeServer?.call(stream);
  }

  Future<void> retryPlayback() async {
    await _retry?.call();
  }

  void cancelAutoNext() {
    if (_autoNextCancelled) return;
    _autoNextCancelled = true;
    notifyListeners();
  }

  void setFullscreen(bool fullscreen) {
    if (_fullscreen == fullscreen) return;
    _fullscreen = fullscreen;
    notifyListeners();
  }

  void beginLoad({required bool newEpisode}) {
    _seekGeneration++;
    _pendingSeekMs = null;
    _audioGeneration++;
    _playbackFailed = false;
    if (newEpisode) _autoNextCancelled = false;
    _state = _state.copyWith(playerState: PlayerState.buffering, controlsVisible: true);
    notifyListeners();
  }

  void failPlayback() {
    _audioGeneration++;
    _playbackFailed = true;
    _state = _state.copyWith(playerState: PlayerState.paused, controlsVisible: true);
    notifyListeners();
  }

  PlayerProviderState _state;
  int _audioGeneration = 0;

  PlayerProvider(this._controller, this._isOffline)
      : _state = PlayerProviderState(
          playerState: PlayerState.paused,
          showSubs: true,
          speed: 1,
          volume: 1,
          controlsVisible: true,
          wakelockEnabled: false,
          currentViewMode: ViewMode.fit,
          pip: false,
        );

  @override
  void dispose() {
    _disposed = true;
    unbindPlayback();
    if (_state.pip && (Platform.isWindows || Platform.isLinux)) {
      unawaited(_disablePip().catchError((Object error) {
        Logs.player.log('[PLAYER] Failed to restore window: $error');
      }));
    }
    if (_state.wakelockEnabled) {
      unawaited(WakelockPlus.disable().catchError((Object _) {}));
    }
    super.dispose();
  }

  VideoController get controller => _controller;

  PlayerProviderState get state => _state;

  bool get isOffline => _isOffline;

  /// Available playback speeds. This list is sorted!
  List<double> get playbackSpeeds => [
        1,
        1.25,
        1.5,
        1.75,
        2,
        if ((currentUserSettings?.enableSuperSpeeds ?? false) &&
            !Platform.isWindows) ...[4, 5, 8, 10]
      ];

  Future<void> fastForward(int seekDuration) => seekTo(Duration(
    milliseconds: (_pendingSeekMs ?? _controller.position ?? 0) + seekDuration * 1000,
  ));

  Future<void> seekTo(Duration position) async {
    final duration = _controller.duration ?? 0;
    if (_disposed || duration <= 0 || _playbackFailed || _changingQuality) return;
    final target = position.inMilliseconds.clamp(0, duration - 1);
    final generation = ++_seekGeneration;
    _pendingSeekMs = target;
    try {
      await _controller.seekTo(Duration(milliseconds: target));
    } finally {
      if (_seekGeneration == generation) _pendingSeekMs = null;
    }
  }

  Future<void> handleWakelock() async {
    final enabled = !_disposed && !_playbackFailed && (_controller.isPlaying ?? false);
    if (_state.wakelockEnabled == enabled) return;
    _state = _state.copyWith(wakelockEnabled: enabled);
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (error) {
      Logs.player.log('[PLAYER] Wakelock unavailable: $error');
    }
  }

  void syncVolume(double volume) {
    if (_disposed || volume == _state.volume) return;
    _state = _state.copyWith(volume: volume);
    notifyListeners();
  }

  void updateVolume(double vol) {
    final volume = vol.clamp(0.0, 1.0);
    if (_disposed || volume == _state.volume) return;
    syncVolume(volume);
    unawaited(_controller.setVolume(volume).catchError((Object error) {
      Logs.player.log('[PLAYER] Volume change failed: $error');
    }));
  }

  void updatePlayState(PlayerState playState) {
    if (_state.playerState == playState) return;
    _state = _state.copyWith(playerState: playState);
    notifyListeners();
  }

  /// Toggle visibility of controls
  void toggleControlsVisibility({bool? action}) {
    if (_playbackFailed || action == _state.controlsVisible) return;
    _state = _state.copyWith(controlsVisible: action ?? !_state.controlsVisible);
    notifyListeners();
  }

  /// Toggle subtitle visibility
  void toggleSubs({bool? action = null}) {
    _state = _state.copyWith(showSubs: action ?? !_state.showSubs);
    notifyListeners();
  }

  /// Index for keeping track of view mode
  int viewModeIndex = 0;

  /// Cycle between view modes
  void cycleViewMode() {
    viewModeIndex = (viewModeIndex + 1) % viewModes.length;
    _state = _state.copyWith(currentViewMode: (viewModes[viewModeIndex]));
    _controller.setFit(_state.currentViewMode.value);
    notifyListeners();
  }

  void syncPipState(bool val) {
    if (_disposed || _state.pip == val) return;
    _state = _state.copyWith(pip: val, controlsVisible: !val || !Platform.isAndroid);
    notifyListeners();
  }

  /// Set pip mode
  Future<bool> setPip(bool val) async {
    if (_disposed || _requestingPip || (val && !(_controller.isInitialized ?? false))) {
      return false;
    }
    if (val == _state.pip) return true;
    if (Platform.isAndroid) {
      if (!val) return false; // The system owns expanding and closing the PiP task.
      _requestingPip = true;
      try {
        return await enterPip(); // Only onPipChanged commits the layout.
      } finally {
        _requestingPip = false;
      }
    }
    if (!Platform.isWindows && !Platform.isLinux) return false;
    syncPipState(val);
    try {
      await (val ? _enablePip() : _disablePip());
      return true;
    } catch (error) {
      syncPipState(false);
      Logs.player.log('[PLAYER] PiP unavailable: $error');
      return false;
    }
  }

  /// Set playback speed
  void setSpeed(double val) {
    _state = _state.copyWith(speed: val);
    _controller.setSpeed(val);
    notifyListeners();
  }

  void resetSpeed() {
    _state = _state.copyWith(speed: 1);
    _controller.setSpeed(1);
    notifyListeners();
  }

  /// Queues external HLS audio only for backends which reload a video variant.
  /// Android keeps its master playlist and selects the actual native tracks.
  void applyAudioForQuality(
      PlayerDataProvider dataProvider, QualityStream? qs) {
    final c = _controller;
    if (c is FvpWrapper)
      c.setExternalAudioStream(dataProvider.externalAudioFor(qs));
  }

  Future<void> refreshAudioTracks(PlayerDataProvider dataProvider) async {
    if (_disposed) return;
    final generation = _audioGeneration;
    final source = dataProvider.state.currentStream;
    final tracks = await _controller.getAudioTracks();
    if (generation != _audioGeneration ||
        !identical(source, dataProvider.state.currentStream)) return;
    dataProvider.updateAudioTracks(tracks, _controller.selectedAudioTrack);
  }

  Future<void> setAudioTrack(AudioStream track,
      {required PlayerDataProvider dataProvider}) async {
    if (_disposed || _changingQuality) throw StateError('Audio source changed');
    final generation = ++_audioGeneration;
    final source = dataProvider.state.currentStream;
    await _controller.setAudioTrack(track);
    if (generation != _audioGeneration ||
        !identical(source, dataProvider.state.currentStream)) return;
    await refreshAudioTracks(dataProvider);
  }

  /// Quality changes retain an exact identity, or one unambiguous rendition.
  /// Language alone is never sufficient (commentary and main audio may match).
  Future<void> setQuality(QualityStream qs,
      {required PlayerDataProvider dataProvider, bool initial = false}) async {
    if (_disposed || _changingQuality || !dataProvider.state.qualities.contains(qs)) {
      throw StateError('Quality is no longer available');
    }
    final generation = ++_audioGeneration;
    final source = dataProvider.state.currentStream;
    final previous = _controller.selectedAudioTrack;
    _changingQuality = true;
    try {
      applyAudioForQuality(dataProvider, qs);
      await _controller.setQuality(qs).timeout(const Duration(seconds: 25));
      if (generation != _audioGeneration ||
          !identical(source, dataProvider.state.currentStream)) return;
      if (!initial) dataProvider.preferredQuality = qs.quality;
      dataProvider.updateCurrentQuality(qs);
      final tracks = await _controller.getAudioTracks().timeout(const Duration(seconds: 5));
      if (generation != _audioGeneration ||
          !identical(source, dataProvider.state.currentStream)) return;
      if (previous != null) {
        final exact = tracks.where((track) =>
            track.backendId == previous.backendId && track.backendId != null);
        final matching = exact.isNotEmpty
            ? exact
            : tracks.where((track) =>
                track.name.isNotEmpty &&
                track.name == previous.name &&
                track.language == previous.language &&
                track.channels == previous.channels &&
                track.groupId == previous.groupId);
        if (matching.length == 1 &&
            matching.single.backendId !=
                _controller.selectedAudioTrack?.backendId) {
          await _controller.setAudioTrack(matching.single);
          if (generation != _audioGeneration) return;
          await refreshAudioTracks(dataProvider);
          return;
        }
      }
      dataProvider.updateAudioTracks(tracks, _controller.selectedAudioTrack);
    } catch (error) {
      if (generation != _audioGeneration ||
          !identical(source, dataProvider.state.currentStream)) return;
      if (!identical(qs, dataProvider.state.currentQuality)) rethrow;
      // A failure enumerating audio must not discard an accepted video variant.
      Logs.player.log('[PLAYER] Audio track refresh failed: $error');
      if (!initial) {
        await refreshAudioTracks(dataProvider);
        rethrow;
      }
    } finally {
      _changingQuality = false;
      if (!_disposed && generation == _audioGeneration) {
        notifyListeners();
        if (!initial) _onQualitySettled?.call();
      }
    }
  }

  Future<void> playPreloadedEpisode(PlayerDataProvider dataProvider) =>
      changeEpisode(dataProvider.state.currentEpIndex + 1);

  // Cache the window size before entering pip
  Size _windowSizeBefore = Size(1280, 720);
  bool _wasMaximized = false;
  Offset _positionBefore = Offset(0, 0);

  Future<void> _disablePip() async {
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setResizable(true);
    await windowManager.setSize(_windowSizeBefore);
    await windowManager.setPosition(_positionBefore);
    if (_wasMaximized) {
      await windowManager.maximize();
    }
    final context = AppWrapper.navKey.currentContext;
    if (context != null) context.read<AppProvider>().showTitleBar = false;
  }

  Future<void> _enablePip() async {
    _wasMaximized = await windowManager.isMaximized();
    if (_disposed || !_state.pip) return;
    if (_wasMaximized) await windowManager.unmaximize();
    _windowSizeBefore = await windowManager.getSize();
    _positionBefore = await windowManager.getPosition();
    if (_disposed || !_state.pip) return;
    await windowManager.setAlwaysOnTop(true);
    if (_disposed || !_state.pip) return;
    await windowManager.setSize(const Size(500, 300));
    if (_disposed || !_state.pip) return;
    await windowManager.setResizable(false);
    await windowManager.setAlignment(Alignment.bottomRight);
    if (_disposed || !_state.pip) return;
    final context = AppWrapper.navKey.currentContext;
    if (context != null) context.read<AppProvider>().showTitleBar = true;
  }
}

class PlayerProviderState {
  final PlayerState playerState;
  final bool showSubs;
  final double speed;
  final double volume;
  final bool controlsVisible;
  final bool wakelockEnabled;
  final ViewMode currentViewMode;
  final bool pip;

  PlayerProviderState({
    required this.playerState,
    required this.showSubs,
    required this.speed,
    required this.volume,
    required this.controlsVisible,
    required this.wakelockEnabled,
    required this.currentViewMode,
    required this.pip,
  });

  PlayerProviderState copyWith({
    PlayerState? playerState,
    bool? showSubs,
    double? speed,
    double? volume,
    bool? controlsVisible,
    bool? wakelockEnabled,
    ViewMode? currentViewMode,
    bool? pip,
  }) {
    return PlayerProviderState(
      playerState: playerState ?? this.playerState,
      showSubs: showSubs ?? this.showSubs,
      speed: speed ?? this.speed,
      volume: volume ?? this.volume,
      controlsVisible: controlsVisible ?? this.controlsVisible,
      wakelockEnabled: wakelockEnabled ?? this.wakelockEnabled,
      currentViewMode: currentViewMode ?? this.currentViewMode,
      pip: pip ?? this.pip,
    );
  }
}
