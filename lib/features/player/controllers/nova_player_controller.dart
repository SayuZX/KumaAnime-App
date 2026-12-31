import 'dart:async';

import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/models/player_state.dart';
import 'package:kumaanime/features/player/services/pip_orientation_service.dart';
import 'package:kumaanime/features/player/services/playback_recovery_service.dart';
import 'package:kumaanime/features/player/services/player_engine.dart';

/// Business-logic controller for the Nova Video Player.
///
/// Decouples playback state, auto-hide chrome, double-tap seek accumulation,
/// speed-hold gestures, resume persistence, next-episode countdown, and
/// playback recovery from both the underlying [NovaPlaybackEngine] and the
/// presentation widgets.
class NovaPlayerController extends ChangeNotifier {
  NovaPlayerController({
    required this.engine,
    AudioLease? callLease,
    this.source = const NovaMediaSource(url: ''),
    this.qualities = const [],
    this.servers = const [],
    this.episodes = const [],
    this.subtitles = const [],
    NovaSubtitleStyle subtitleStyle = const NovaSubtitleStyle(),
    this.skipDurationSeconds = 10,
    this.autoHideDelay = const Duration(seconds: 4),
    this.availableSpeeds = const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0],
    this.allowPortraitShell = true,
    this.initialBrightness = 0.7,
    this.resumePosition,
    PlaybackRecoveryService? recoveryService,
    PipOrientationService? orientationService,
    this.onSelectQuality,
    this.onSelectServer,
    this.onSelectEpisode,
    this.onSelectSubtitle,
    this.onSubtitleStyleChanged,
    this.onBrightnessChanged,
    this.onSaveResumePosition,
    this.onFallbackServer,
    this.onRetryRequested,
    this.onExitRequested,
    this.onPipToggled,
  }) : _callLease = callLease,
       _subtitleStyle = subtitleStyle,
       _brightness = initialBrightness.clamp(0.0, 1.0),
       orientationService = orientationService ?? PipOrientationService() {
    recovery =
        recoveryService ??
        PlaybackRecoveryService(
          onRetry: _performRecoveryRetry,
          onFallbackServer: onFallbackServer,
        );
    if (_callLease == null) {
      _focus.registerVideoPauser(_pauseForFocus, capture: _capturePlayback);
    }
    engine.snapshot.addListener(_onEngineSnapshot);
    _onEngineSnapshot();
  }

  final NovaPlaybackEngine engine;
  final PipOrientationService orientationService;
  late final PlaybackRecoveryService recovery;

  NovaMediaSource source;
  List<NovaQualityOption> qualities;
  List<NovaServerOption> servers;
  List<NovaEpisodeItem> episodes;
  List<NovaSubtitleTrack> subtitles;
  NovaSubtitleStyle _subtitleStyle;

  final int skipDurationSeconds;
  final Duration autoHideDelay;
  final List<double> availableSpeeds;
  final bool allowPortraitShell;
  final double initialBrightness;
  final Duration? resumePosition;

  final Future<void> Function(NovaQualityOption option)? onSelectQuality;
  final Future<void> Function(NovaServerOption option)? onSelectServer;
  final Future<void> Function(NovaEpisodeItem episode)? onSelectEpisode;
  final Future<void> Function(NovaSubtitleTrack track)? onSelectSubtitle;
  final ValueChanged<NovaSubtitleStyle>? onSubtitleStyleChanged;
  final ValueChanged<double>? onBrightnessChanged;
  final void Function(Duration position, Duration duration)?
  onSaveResumePosition;
  final Future<bool> Function()? onFallbackServer;
  final Future<void> Function()? onRetryRequested;
  final VoidCallback? onExitRequested;
  final Future<void> Function(bool enabled)? onPipToggled;

  // Granular ValueNotifiers prevent high-frequency updates from rebuilding
  // unrelated layers of the player viewport.
  final ValueNotifier<NovaTimelineState> timeline =
      ValueNotifier<NovaTimelineState>(const NovaTimelineState());
  final ValueNotifier<bool> controlsVisible = ValueNotifier<bool>(true);
  final ValueNotifier<bool> controlsLocked = ValueNotifier<bool>(false);
  final ValueNotifier<bool> fullscreen = ValueNotifier<bool>(false);
  final ValueNotifier<NovaGestureHudState> gestureHud =
      ValueNotifier<NovaGestureHudState>(NovaGestureHudState.empty);
  final ValueNotifier<NovaSeekFeedbackState> seekFeedback =
      ValueNotifier<NovaSeekFeedbackState>(NovaSeekFeedbackState.hidden);
  final ValueNotifier<NovaNextEpisodeState> nextEpisode =
      ValueNotifier<NovaNextEpisodeState>(NovaNextEpisodeState.hidden);
  final ValueNotifier<NovaSkipPrompt?> skipPrompt =
      ValueNotifier<NovaSkipPrompt?>(null);

  Timer? _autoHideTimer;
  Timer? _hudTimer;
  Timer? _seekFeedbackTimer;
  Timer? _nextEpisodeTimer;
  double _brightness;
  double? _speedBeforeHold;
  bool _sheetOpen = false;
  bool _appliedInitialResume = false;
  bool _resumeOnForeground = false;
  bool _disposed = false;
  int _lastSavedSecond = -1;
  NovaPlaybackSnapshot? _lastSnapshot;
  int _seekGeneration = 0;
  Duration? _pendingSeek;
  bool _pipPending = false;
  bool _backgrounded = false;
  // A room's transport is driven by the server clock under the call's lease.
  // It must not replace the suspended player's focus or resume callback.
  final AudioLease? _callLease;
  final _focus = MediaAudioCoordinator.instance;
  int _playIntent = 0;
  final _pointers = <int>{};

  NovaPlaybackSnapshot get snapshot => engine.snapshot.value;
  NovaSubtitleStyle get subtitleStyle => _subtitleStyle;
  double get brightness => _brightness;
  bool get hasNextEpisode =>
      episodes.isNotEmpty && source.episodeIndex + 1 < episodes.length;
  bool get hasPreviousEpisode => episodes.isNotEmpty && source.episodeIndex > 0;
  bool get supportsPip => engine.supportsPip;

  Future<void> Function()? _capturePlayback() {
    if (_disposed || _backgrounded || !snapshot.isPlaying) return null;
    final intent = _playIntent;
    final selected = source;
    return () async {
      if (!_disposed &&
          !_backgrounded &&
          _playIntent == intent &&
          identical(source, selected) &&
          snapshot.status == NovaPlaybackStatus.paused) {
        await _playWithFocus();
      }
    };
  }

  Future<void> _pauseForFocus() async {
    if (_disposed) return;
    _resumeOnForeground = false;
    if (snapshot.isPlaying || snapshot.isBuffering) await engine.pause();
  }

  Future<void> _playWithFocus() async {
    if (_callLease != null) return;
    final intent = _playIntent;
    if (!await _focus.claimForPlayback(_pauseForFocus) ||
        _disposed ||
        _backgrounded ||
        _playIntent != intent)
      return;
    await engine.play();
  }

  Future<void> _protectPlayback() async {
    if (_focus.activeOwner == MediaAudioOwner.interrupted) {
      await engine.pause();
      return;
    }
    if (!await _focus.claimForPlayback(_pauseForFocus) &&
        !_disposed &&
        snapshot.isPlaying &&
        _focus.activeOwner != MediaAudioOwner.interrupted)
      await engine.pause();
  }

  void _onEngineSnapshot() {
    if (_disposed) return;
    final snap = engine.snapshot.value;
    final previous = _lastSnapshot;
    _lastSnapshot = snap;
    final statusChanged = previous?.status != snap.status;
    if (statusChanged && snap.isPlaying && _callLease == null) {
      unawaited(_protectPlayback());
      if (!identical(_lastSnapshot, snap)) return;
    }
    final pipChanged = previous?.isPip != snap.isPip;
    if (statusChanged || pipChanged) {
      if (snap.isPip) {
        hideControls();
      } else if (previous?.isPip == true ||
          snap.status == NovaPlaybackStatus.paused ||
          snap.status == NovaPlaybackStatus.completed) {
        showControls();
      } else {
        _scheduleAutoHide();
      }
      if (pipChanged && previous != null) unawaited(_applyViewport());
    }

    // Apply initial resume position once engine reports initialized.
    if (!_appliedInitialResume &&
        snap.isInitialized &&
        resumePosition != null &&
        resumePosition! > const Duration(seconds: 2)) {
      _appliedInitialResume = true;
      unawaited(engine.seekTo(resumePosition!));
      if (!identical(_lastSnapshot, snap)) return;
    }

    // Update isolated timeline notifier (does not notify full controller listeners).
    final prev = timeline.value;
    if (prev.position != snap.position ||
        prev.duration != snap.duration ||
        prev.buffered != snap.buffered) {
      timeline.value = prev.copyWith(
        position: snap.position,
        duration: snap.duration,
        buffered: snap.buffered,
      );
    }

    // Periodic resume checkpoint every 15s of playback.
    final sec = snap.position.inSeconds;
    if (snap.isPlaying &&
        snap.duration.inSeconds > 0 &&
        sec > 0 &&
        (sec - _lastSavedSecond).abs() >= 15) {
      _lastSavedSecond = sec;
      onSaveResumePosition?.call(snap.position, snap.duration);
    }

    // Manage wakelock + buffering recovery watchdog.
    unawaited(
      orientationService.setWakelock(snap.isPlaying || snap.isBuffering),
    );
    if ((snap.isPlaying && previous?.position != snap.position ||
            snap.status == NovaPlaybackStatus.paused) &&
        recovery.state.value.attempt > 0) {
      recovery.reset();
    }
    recovery.trackBuffering(
      snap.status == NovaPlaybackStatus.buffering && !_backgrounded,
      hasAlternativeServer: servers.length > 1,
    );

    if (snap.hasError &&
        !recovery.state.value.isRecovering &&
        !recovery.state.value.hasFatalError) {
      unawaited(
        recovery.handleFailure(
          snap.errorMessage ?? 'Playback error',
          hasAlternativeServer: servers.length > 1,
        ),
      );
    }

    if (statusChanged && snap.status == NovaPlaybackStatus.completed) {
      if (_callLease == null) unawaited(_focus.finishPlayback(_pauseForFocus));
      controlsVisible.value = true;
      _autoHideTimer?.cancel();
      onSaveResumePosition?.call(snap.position, snap.duration);
      if (hasNextEpisode && !nextEpisode.value.visible) {
        startNextEpisodeCountdown();
      }
    }

    if (statusChanged ||
        pipChanged ||
        previous?.speed != snap.speed ||
        previous?.fit != snap.fit ||
        previous?.isInitialized != snap.isInitialized) {
      notifyListeners();
    }
  }

  /// Loads a new source through the swappable [engine].
  Future<void> loadSource(
    NovaMediaSource nextSource, {
    Duration? resumeAt,
  }) async {
    if (_disposed) return;
    cancelNextEpisodeCountdown();
    recovery.reset();
    ++_playIntent;
    source = nextSource;
    ++_seekGeneration;
    _pendingSeek = null;
    cancelScrub();
    _appliedInitialResume = true;
    notifyListeners();
    try {
      if (!await _focus.claimForPlayback(_pauseForFocus) ||
          _disposed ||
          !identical(nextSource, source))
        return;
      await engine.load(nextSource);
      if (!_disposed && resumeAt != null && resumeAt > Duration.zero) {
        await engine.seekTo(resumeAt);
      }
      _scheduleAutoHide();
    } catch (error) {
      if (_disposed ||
          recovery.state.value.isRecovering ||
          recovery.state.value.hasFatalError)
        return;
      await recovery.handleFailure(
        error.toString(),
        hasAlternativeServer: servers.length > 1,
      );
    }
  }

  void updateCatalog({
    NovaMediaSource? source,
    List<NovaQualityOption>? qualities,
    List<NovaServerOption>? servers,
    List<NovaEpisodeItem>? episodes,
    List<NovaSubtitleTrack>? subtitles,
    NovaSubtitleStyle? subtitleStyle,
    NovaSkipPrompt? skipPrompt,
    bool clearSkipPrompt = false,
  }) {
    if (_disposed) return;
    if (source != null) {
      if (this.source.url != source.url ||
          this.source.episodeIndex != source.episodeIndex) {
        ++_seekGeneration;
        ++_playIntent;
        _pendingSeek = null;
        _resumeOnForeground = false;
        cancelScrub();
        cancelNextEpisodeCountdown();
      }
      this.source = source;
    }
    if (qualities != null) this.qualities = qualities;
    if (servers != null) this.servers = servers;
    if (episodes != null) this.episodes = episodes;
    if (subtitles != null) this.subtitles = subtitles;
    if (subtitleStyle != null) _subtitleStyle = subtitleStyle;
    if (clearSkipPrompt) {
      this.skipPrompt.value = null;
    } else if (skipPrompt != null) {
      this.skipPrompt.value = skipPrompt;
    }
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    if (_disposed) return;
    ++_playIntent;
    cancelNextEpisodeCountdown();
    if (snapshot.isPlaying || snapshot.status == NovaPlaybackStatus.buffering) {
      await engine.pause();
      if (_disposed) return;
      onSaveResumePosition?.call(snapshot.position, snapshot.duration);
      showControls(persist: true);
    } else {
      await _playWithFocus();
      if (!_disposed) showControls();
    }
  }

  Future<void> seekTo(Duration target) async {
    if (_disposed) return;
    cancelNextEpisodeCountdown();
    ++_playIntent;
    final dur = snapshot.duration;
    final clamped = dur > Duration.zero
        ? Duration(
            milliseconds: target.inMilliseconds.clamp(0, dur.inMilliseconds),
          )
        : (target < Duration.zero ? Duration.zero : target);
    final generation = ++_seekGeneration;
    _pendingSeek = clamped;
    try {
      await engine.seekTo(clamped);
      if (_disposed || generation != _seekGeneration) return;
      timeline.value = timeline.value.copyWith(position: clamped);
    } finally {
      if (!_disposed && generation == _seekGeneration) {
        _pendingSeek = null;
        cancelScrub();
        _scheduleAutoHide();
      }
    }
  }

  Future<void> seekRelative(
    int deltaSeconds, {
    bool showFeedback = true,
  }) async {
    if (_disposed || controlsLocked.value) return;
    final base = _pendingSeek ?? timeline.value.displayPosition;
    final target = base + Duration(seconds: deltaSeconds);
    if (showFeedback) {
      final prev = seekFeedback.value;
      final isForward = deltaSeconds >= 0;
      final accumulated = (prev.visible && prev.isForward == isForward)
          ? prev.totalSeconds + deltaSeconds.abs()
          : deltaSeconds.abs();
      seekFeedback.value = NovaSeekFeedbackState(
        visible: true,
        isForward: isForward,
        totalSeconds: accumulated,
        revision: prev.revision + 1,
      );
      _seekFeedbackTimer?.cancel();
      _seekFeedbackTimer = Timer(const Duration(milliseconds: 700), () {
        if (!_disposed) seekFeedback.value = NovaSeekFeedbackState.hidden;
      });
    }
    await seekTo(target);
  }

  void cancelScrub() {
    if (_disposed || !timeline.value.isScrubbing) return;
    timeline.value = timeline.value.copyWith(
      isScrubbing: false,
      clearScrub: true,
    );
    _scheduleAutoHide();
  }

  void beginScrub(Duration position) {
    if (_disposed || controlsLocked.value) return;
    cancelNextEpisodeCountdown();
    ++_seekGeneration;
    _pendingSeek = null;
    controlsVisible.value = true;
    _autoHideTimer?.cancel();
    timeline.value = timeline.value.copyWith(
      isScrubbing: true,
      scrubPosition: position,
    );
  }

  void updateScrub(Duration position) {
    if (_disposed || !timeline.value.isScrubbing) return;
    timeline.value = timeline.value.copyWith(
      isScrubbing: true,
      scrubPosition: position,
    );
  }

  Future<void> endScrub(Duration position) async {
    if (_disposed) return;
    await seekTo(position);
  }

  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    await engine.setSpeed(speed);
    if (_disposed) return;
    _scheduleAutoHide();
    notifyListeners();
  }

  Future<void> startSpeedHold({double boostSpeed = 2.0}) async {
    if (_disposed || controlsLocked.value || !snapshot.isPlaying) return;
    _speedBeforeHold ??= snapshot.speed;
    final target = boostSpeed.clamp(1.5, availableSpeeds.last.clamp(2.0, 4.0));
    await engine.setSpeed(target);
    if (_disposed || _speedBeforeHold == null) return;
    _showHud(
      NovaGestureHudState(
        kind: NovaGestureHudKind.speed,
        value: target,
        label: '${_formatSpeed(target)}x',
      ),
      autoDismiss: false,
    );
  }

  Future<void> adjustSpeedHold(double deltaStep) async {
    if (_disposed || _speedBeforeHold == null) return;
    final next = (snapshot.speed + deltaStep).clamp(1.5, 4.0);
    final snapped = (next * 4).round() / 4.0;
    if ((snapped - snapshot.speed).abs() < 0.05) return;
    await engine.setSpeed(snapped);
    if (_disposed || _speedBeforeHold == null) return;
    _showHud(
      NovaGestureHudState(
        kind: NovaGestureHudKind.speed,
        value: snapped,
        label: '${_formatSpeed(snapped)}x',
      ),
      autoDismiss: false,
    );
  }

  Future<void> endSpeedHold() async {
    if (_disposed || _speedBeforeHold == null) return;
    final restore = _speedBeforeHold!;
    _speedBeforeHold = null;
    gestureHud.value = NovaGestureHudState.empty;
    await engine.setSpeed(restore);
  }

  void updateBrightness(double value) {
    if (_disposed || controlsLocked.value) return;
    _brightness = value.clamp(0.0, 1.0);
    if (onBrightnessChanged != null) {
      onBrightnessChanged!(_brightness);
    } else {
      unawaited(orientationService.setBrightness(_brightness));
    }
    _showHud(
      NovaGestureHudState(
        kind: NovaGestureHudKind.brightness,
        value: _brightness,
        label: '${(_brightness * 100).round()}%',
      ),
    );
  }

  Future<void> updateVolume(double value) async {
    if (_disposed || controlsLocked.value) return;
    final clamped = value.clamp(0.0, 1.0);
    if (clamped == snapshot.volume) return;
    _showHud(
      NovaGestureHudState(
        kind: NovaGestureHudKind.volume,
        value: clamped,
        label: clamped <= 0.01 ? 'Muted' : '${(clamped * 100).round()}%',
      ),
    );
    await engine.setVolume(clamped);
  }

  Future<void> cycleFit() async {
    if (_disposed) return;
    final next = snapshot.fit.next();
    await engine.setFit(next);
    if (_disposed) return;
    _scheduleAutoHide();
    notifyListeners();
  }

  Future<void> selectQuality(NovaQualityOption option) async {
    if (_disposed) return;
    qualities = [
      for (final q in qualities)
        NovaQualityOption(
          id: q.id,
          label: q.label,
          width: q.width,
          height: q.height,
          bitrate: q.bitrate,
          url: q.url,
          isAuto: q.isAuto,
          isSelected: q.id == option.id,
        ),
    ];
    source = source.copyWith(qualityLabel: option.label);
    notifyListeners();
    if (onSelectQuality != null) {
      await onSelectQuality!(option);
    } else {
      await engine.setQuality(option);
    }
    _scheduleAutoHide();
  }

  Future<void> selectServer(NovaServerOption option) async {
    if (_disposed) return;
    servers = [
      for (final s in servers)
        NovaServerOption(
          id: s.id,
          name: s.name,
          provider: s.provider,
          quality: s.quality,
          isDub: s.isDub,
          isSelected: s.id == option.id,
        ),
    ];
    source = source.copyWith(serverLabel: option.name);
    recovery.reset();
    notifyListeners();
    await onSelectServer?.call(option);
    _scheduleAutoHide();
  }

  Future<void> selectEpisode(NovaEpisodeItem episode) async {
    if (_disposed) return;
    cancelNextEpisodeCountdown();
    await onSelectEpisode?.call(episode);
    _scheduleAutoHide();
  }

  Future<void> playNextEpisode() async {
    if (_disposed || !hasNextEpisode) return;
    final next = episodes[source.episodeIndex + 1];
    await selectEpisode(next);
  }

  Future<void> playPreviousEpisode() async {
    if (_disposed || !hasPreviousEpisode) return;
    final prev = episodes[source.episodeIndex - 1];
    await selectEpisode(prev);
  }

  Future<void> selectSubtitle(NovaSubtitleTrack track) async {
    if (_disposed) return;
    subtitles = [
      for (final t in subtitles)
        NovaSubtitleTrack(
          id: t.id,
          label: t.label,
          language: t.language,
          sourceUrl: t.sourceUrl,
          isOff: t.isOff,
          isSelected: t.id == track.id,
        ),
    ];
    _subtitleStyle = _subtitleStyle.copyWith(enabled: !track.isOff);
    notifyListeners();
    onSubtitleStyleChanged?.call(_subtitleStyle);
    await onSelectSubtitle?.call(track);
  }

  void updateSubtitleStyle(NovaSubtitleStyle style) {
    if (_disposed) return;
    _subtitleStyle = style;
    onSubtitleStyleChanged?.call(style);
    notifyListeners();
  }

  Future<void> executeSkipPrompt() async {
    if (_disposed) return;
    final prompt = skipPrompt.value;
    if (prompt == null) return;
    await seekTo(prompt.targetPosition);
    if (!_disposed && skipPrompt.value == prompt) skipPrompt.value = null;
  }

  void toggleControls() {
    if (_disposed) return;
    if (controlsVisible.value) {
      hideControls();
    } else {
      showControls();
    }
  }

  void showControls({bool persist = false}) {
    if (_disposed) return;
    controlsVisible.value = true;
    if (persist) {
      _autoHideTimer?.cancel();
    } else {
      _scheduleAutoHide();
    }
  }

  void hideControls() {
    if (_disposed) return;
    if (nextEpisode.value.visible) cancelNextEpisodeCountdown();
    _autoHideTimer?.cancel();
    controlsVisible.value = false;
  }

  void setSheetOpen(bool open) {
    if (_disposed) return;
    _sheetOpen = open;
    if (open) {
      cancelNextEpisodeCountdown();
      _autoHideTimer?.cancel();
    } else {
      _scheduleAutoHide();
    }
  }

  void toggleLock() {
    if (_disposed) return;
    controlsLocked.value = !controlsLocked.value;
    cancelScrub();
    unawaited(endSpeedHold());
    showControls();
  }

  Future<void> _applyViewport() => orientationService.applyViewportMode(
    fullscreen: fullscreen.value,
    portraitShellAllowed: allowPortraitShell,
    inPip: snapshot.isPip,
  );

  Future<void> setFullscreen(bool value) async {
    if (_disposed || snapshot.isPip || fullscreen.value == value) return;
    fullscreen.value = value;
    showControls();
    await _applyViewport();
  }

  Future<void> toggleFullscreen() => setFullscreen(!fullscreen.value);

  Future<void> togglePip() async {
    if (_disposed || _pipPending || !supportsPip || !snapshot.isInitialized)
      return;
    _pipPending = true;
    try {
      await (onPipToggled ?? engine.setPip)(!snapshot.isPip);
    } catch (error) {
      if (!_disposed) {
        showControls();
        AppNotification.warning('Picture-in-Picture unavailable');
      }
    } finally {
      _pipPending = false;
    }
  }

  /// Handles app lifecycle pause/resume without losing playback state.
  Future<void> handleLifecycleState(AppLifecycleState state) async {
    if (_disposed) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (snapshot.isPip || _backgrounded) return;
      _backgrounded = true;
      recovery.trackBuffering(false);
      _pointers.clear();
      cancelScrub();
      unawaited(endSpeedHold());
      _autoHideTimer?.cancel();
      onSaveResumePosition?.call(snapshot.position, snapshot.duration);
      if (snapshot.isPlaying ||
          snapshot.status == NovaPlaybackStatus.buffering) {
        _resumeOnForeground = true;
        await engine.pause();
      }
    } else if (state == AppLifecycleState.resumed) {
      _backgrounded = false;
      if (fullscreen.value) unawaited(_applyViewport());
      _scheduleAutoHide();
      if (_resumeOnForeground) {
        _resumeOnForeground = false;
        await _playWithFocus();
      }
    }
  }

  Future<void> retryPlayback() async {
    if (_disposed) return;
    recovery.reset();
    if (onRetryRequested != null) {
      await onRetryRequested!();
    } else if (source.url.isNotEmpty) {
      final resumeAt = snapshot.position;
      await loadSource(source, resumeAt: resumeAt);
    }
  }

  Future<void> _performRecoveryRetry(int attempt) async {
    if (_disposed) return;
    if (onRetryRequested != null) {
      await onRetryRequested!();
    } else if (source.url.isNotEmpty) {
      final resumeAt = timeline.value.position;
      final recoveringSource = source;
      if (!await _focus.claimForPlayback(_pauseForFocus) ||
          _disposed ||
          !identical(source, recoveringSource))
        return;
      await engine.load(recoveringSource);
      if (_disposed || !identical(source, recoveringSource)) return;
      if (resumeAt > Duration.zero) await engine.seekTo(resumeAt);
      if (!_disposed &&
          !_backgrounded &&
          identical(source, recoveringSource) &&
          !snapshot.isPlaying) {
        await _playWithFocus();
      }
    } else {
      throw StateError('No video source selected');
    }
  }

  void startNextEpisodeCountdown({int seconds = 8}) {
    if (_disposed ||
        !hasNextEpisode ||
        _sheetOpen ||
        snapshot.isPip ||
        controlsLocked.value)
      return;
    showControls(persist: true);
    final next = episodes[source.episodeIndex + 1];
    _nextEpisodeTimer?.cancel();
    nextEpisode.value = NovaNextEpisodeState(
      visible: true,
      nextTitle: next.title,
      episodeLabel: 'Episode ${next.number}',
      remainingSeconds: seconds,
      totalSeconds: seconds,
    );
    _nextEpisodeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed) {
        timer.cancel();
        return;
      }
      final left = nextEpisode.value.remainingSeconds - 1;
      if (left <= 0) {
        timer.cancel();
        nextEpisode.value = NovaNextEpisodeState.hidden;
        unawaited(playNextEpisode());
      } else {
        nextEpisode.value = NovaNextEpisodeState(
          visible: true,
          nextTitle: next.title,
          episodeLabel: 'Episode ${next.number}',
          remainingSeconds: left,
          totalSeconds: seconds,
        );
      }
    });
  }

  void cancelNextEpisodeCountdown() {
    _nextEpisodeTimer?.cancel();
    _nextEpisodeTimer = null;
    if (!_disposed && nextEpisode.value.visible) {
      nextEpisode.value = NovaNextEpisodeState.hidden;
    }
  }

  Future<void> finishPlayback() {
    ++_playIntent;
    _resumeOnForeground = false;
    cancelNextEpisodeCountdown();
    return _callLease == null
        ? _focus.finishPlayback(_pauseForFocus)
        : Future<void>.value();
  }

  void pointerDown(int pointer) {
    if (_disposed) return;
    _pointers.add(pointer);
    _autoHideTimer?.cancel();
  }

  void pointerUp(int pointer) {
    if (_disposed) return;
    _pointers.remove(pointer);
    _scheduleAutoHide();
  }

  bool get _canHide =>
      !_disposed &&
      !_backgrounded &&
      !_sheetOpen &&
      _pointers.isEmpty &&
      !timeline.value.isScrubbing &&
      !snapshot.isPip &&
      controlsVisible.value &&
      snapshot.isPlaying;

  void _scheduleAutoHide() {
    _autoHideTimer?.cancel();
    if (!_canHide) return;
    _autoHideTimer = Timer(autoHideDelay, () {
      if (_canHide) controlsVisible.value = false;
    });
  }

  void _showHud(NovaGestureHudState state, {bool autoDismiss = true}) {
    gestureHud.value = state;
    _hudTimer?.cancel();
    if (autoDismiss) {
      _hudTimer = Timer(const Duration(milliseconds: 900), () {
        if (!_disposed) gestureHud.value = NovaGestureHudState.empty;
      });
    }
  }

  static String _formatSpeed(double speed) {
    if (speed == speed.roundToDouble()) return speed.toStringAsFixed(0);
    return speed.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _autoHideTimer?.cancel();
    _hudTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    _nextEpisodeTimer?.cancel();
    engine.snapshot.removeListener(_onEngineSnapshot);
    if (_callLease == null) {
      _focus.unregisterVideoPauser(_pauseForFocus);
      unawaited(_focus.finishPlayback(_pauseForFocus));
    }
    recovery.dispose();
    unawaited(orientationService.restoreOnExit());
    timeline.dispose();
    controlsVisible.dispose();
    controlsLocked.dispose();
    fullscreen.dispose();
    gestureHud.dispose();
    seekFeedback.dispose();
    nextEpisode.dispose();
    skipPrompt.dispose();
    super.dispose();
  }
}
