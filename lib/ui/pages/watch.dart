import 'dart:async';
import 'dart:io';

import 'package:kumaanime/ui/android/pages/watch/androidWatchBody.dart';
import 'package:kumaanime/ui/android/pages/watch/androidWatchQuotaPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';

import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/commons/systemBars.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/features/player/controls/player_chrome_frame.dart';
import 'package:kumaanime/features/player/services/watch_playback_policy.dart';
import 'package:kumaanime/features/player/services/watch_progress.dart';
import 'package:kumaanime/core/services/watchSessionTracker.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/bottomSheets/watchSocialSheet.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/player/controls.dart';
import 'package:kumaanime/ui/models/widgets/player/gestureOverlay.dart';
import 'package:kumaanime/ui/models/widgets/player/watchGestureFeedback.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subViewer.dart';
import 'package:better_player/better_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/ui/ui.dart';

class Watch extends StatefulWidget {
  final VideoController controller;
  final bool localSource;
  const Watch({super.key, required this.controller, this.localSource = false});

  @override
  State<Watch> createState() => _WatchState();
}

class _WatchState extends State<Watch> with WidgetsBindingObserver {
  late VideoController controller;
  late final SubtitleController _subController;
  Future<void> _subtitleSettings = Future.value();
  PlayerDataProvider? _playerDataProvider;
  AudioProvider? _audioProvider;
  PlayerProvider? _playerProvider;
  AppProvider? _appProvider;
  final _surfaceKey = GlobalKey();
  bool? _appliedFullscreen;
  bool _routeActive = false;
  bool _brightnessChanged = false;
  final _activePointers = <int>{};
  int? _seekOriginMs;
  final _feedback = WatchGestureFeedback();

  int? _countedEpIndex;
  WatchSessionTracker? _sessionTracker;
  int _loadGeneration = 0;
  int? _retryIndex;
  int _lastPositionMs = 0;
  int _lastDurationMs = 0;
  bool _wasPlaying = false;
  final _focus = MediaAudioCoordinator.instance;
  int _focusLosses = 0;
  Future<void>? _startingVideo;
  bool _countdownVisible = false;
  int? _queuedEpisode;
  bool _backgrounded = false;
  bool _resumeOnForeground = false;
  bool _finished = false;
  bool _refreshedSources = false;
  Timer? _bufferingTimer;
  final _progress = WatchProgress();

  bool _leavingPlayer = false;
  bool _pipAutoEnterArmed = false;

  DatabaseInfo? _animeInfo;
  int? _selectedPage;
  List<List<int>>? _episodePages;

  Future<void> _fetchAnimeInfo() async {
    try {
      final id = context.read<PlayerDataProvider>().showId;
      if (id <= 0) return;
      final info = await DatabaseHandler().getAnimeInfo(id);
      if (mounted && !_leavingPlayer) setState(() => _animeInfo = info);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _fetchAnimeInfo();

    controller = widget.controller;
    _focus.registerVideoPauser(_pauseForMusic, capture: _capturePlayback);
    _subController = SubtitleController();
    _subController.addListener(_onSubtitleError);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _leavingPlayer) return;
      _initCallbacks();
      _initialize();
    });

    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final data = context.read<PlayerDataProvider>();
    if (!identical(data, _playerDataProvider)) {
      _episodePages = null;
      _selectedPage = null;
    }
    _playerDataProvider = data;
    _playerProvider = context.read<PlayerProvider>();
    _appProvider = context.read<AppProvider>();
    try {
      _audioProvider = context.read<AudioProvider>();
    } catch (_) {
      _audioProvider = null;
    }
  }

  void _onSubtitleError() {
    if (_subController.errorMessage != null &&
        mounted &&
        !_leavingPlayer &&
        _playerProvider?.state.showSubs == true) {
      AppNotification.error(_subController.errorMessage!);
    }
  }

  void _loadExternalSubtitles() {
    if (widget.localSource || !mounted || _leavingPlayer) return;
    final data = _playerDataProvider!;
    final state = data.state;
    final episode = data.epLinks.elementAtOrNull(state.currentEpIndex);
    final stream = state.currentStream;
    _subController.loadSubtitlesForEpisode(
      data.showId,
      episode?.episodeNumber ?? 1,
      data.subtitleSettings.defaultLanguage,
      streamSubtitleUrl: stream.subtitle,
      streamSubtitleFormat: stream.subtitleFormat,
      headers: stream.customHeaders,
      title: data.showTitle,
      altTitles: [
        ...?_animeInfo?.title.values.whereType<String>(),
        ...?_animeInfo?.synonyms.whereType<String>(),
      ],
      contentKind: data.contentKind,
    );
  }

  Future<void> Function()? _capturePlayback() {
    if (controller.isPlaying != true ||
        _backgrounded ||
        !_isPlayerReady ||
        _finished ||
        _leavingPlayer)
      return null;
    final generation = _loadGeneration;
    final position = controller.position;
    final losses = _focusLosses;
    return () async {
      if (!_current(generation) ||
          _backgrounded ||
          !_isPlayerReady ||
          _focusLosses != losses + 1 ||
          _finished ||
          _hasPlaybackError ||
          controller.isPlaying == true ||
          _playerProvider?.changingQuality == true)
        return;
      if (position != null &&
          ((controller.position ?? position) - position).abs() > 1000)
        return;
      await _playWithFocus(generation);
    };
  }

  Future<void> _pauseForMusic() async {
    if (!mounted || _leavingPlayer) return;
    ++_focusLosses;
    _resumeOnForeground = false;
    final starting = _startingVideo;
    if (starting != null) {
      await controller.pause();
      await starting;
    }
    if (mounted && !_leavingPlayer) await controller.pause();
  }

  Future<void> _playWithFocus(int generation) async {
    if (!_current(generation) || _backgrounded || _queuedEpisode != null)
      return;
    if (!await _focus.claimForPlayback(_pauseForMusic)) return;
    if (!_current(generation) ||
        _backgrounded ||
        _queuedEpisode != null ||
        _focus.activeOwner != MediaAudioOwner.video)
      return;
    final starting = _startingVideo = controller.play();
    try {
      await starting;
    } finally {
      if (_startingVideo == starting) _startingVideo = null;
    }
  }

  Future<void> _finishPlayback() async {
    final generation = _loadGeneration;
    await controller.pause();
    if (_leavingPlayer ||
        (_current(generation) && controller.isPlaying != true)) {
      await _focus.finishPlayback(_pauseForMusic);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    final inPip = _isInPip && Platform.isAndroid;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (inPip || _backgrounded || _leavingPlayer) return;
      _backgrounded = true;
      _cancelInteractions();
      _saveProgress();
      _cancelBufferingTimeout();
      if (controller.isPlaying == true ||
          _startingVideo != null ||
          (_playerProvider?.changingQuality == true && _wasPlaying)) {
        _resumeOnForeground = true;
        unawaited(controller.pause());
      }
      _pipAutoEnterArmed = false;
      setPipAutoEnterEnabled(false);
    } else if (state == AppLifecycleState.resumed && !_leavingPlayer) {
      _backgrounded = false;
      _restoreViewport();
      if (_resumeOnForeground && _isPlayerReady) {
        _resumeOnForeground = false;
        unawaited(_playWithFocus(_loadGeneration));
      }
      _syncPipAutoEnter();
      _scheduleHide();
    }
  }

  bool get _isInPip => _playerProvider?.state.pip ?? false;

  void _syncPipAutoEnter() {
    if (!Platform.isAndroid || !mounted) return;
    final wanted =
        (controller.isPlaying ?? false) &&
        !_leavingPlayer &&
        !_backgrounded &&
        _isPlayerReady &&
        _routeActive &&
        (currentUserSettings?.enablePipOnMinimize ?? false);
    if (wanted == _pipAutoEnterArmed) return;
    _pipAutoEnterArmed = wanted;
    setPipAutoEnterEnabled(wanted);
  }

  StreamSubscription<bool>? _pipSubscription;

  void _initCallbacks() {
    if (!Platform.isAndroid) return;
    _pipSubscription = pipChanges.listen((inPip) async {
      if (!mounted || _leavingPlayer) return;
      _playerProvider?.syncPipState(inPip);
      _cancelInteractions();
      if (inPip) {
        _appliedFullscreen = null;
        _backgrounded = false;
        if (_resumeOnForeground && _isPlayerReady) {
          _resumeOnForeground = false;
          await _playWithFocus(_loadGeneration);
        }
      } else {
        final state = WidgetsBinding.instance.lifecycleState;
        if (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused) {
          didChangeAppLifecycleState(state!);
          _resumeOnForeground = false;
        } else {
          _restoreViewport();
          _scheduleHide();
        }
      }
      if (!mounted || _leavingPlayer) return;
      unawaited(_playerProvider?.handleWakelock());
      _syncPipAutoEnter();
    });
  }

  bool _shouldBlockPlayback(WatchSessionStart start) =>
      start != WatchSessionStart.started;

  Future<void> _handleSessionDenied(WatchSessionStart start) async {
    await controller.pause();
    if (!mounted || _leavingPlayer) return;
    _leavePlayer();
    final loc = AppLocalizations.of(context);
    final quotaExhausted =
        start == WatchSessionStart.quotaExhausted ||
        start == WatchSessionStart.deviceQuotaExhausted;
    if (start == WatchSessionStart.standingRestricted || start == WatchSessionStart.standingUnavailable) {
      AppNotification.warning(start == WatchSessionStart.standingRestricted ? loc.standingRestricted : loc.ncStandingFailed);
      final navigator = Navigator.of(context);
      final route = ModalRoute.of(context);
      if (route == null) return;
      if (!route.isCurrent) navigator.popUntil((candidate) => candidate == route || candidate.isFirst);
      if (!mounted || !route.isCurrent) return;
      await navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const AndroidNChatAccountPage(standing: true)),
      );
      return;
    }
    if (quotaExhausted) {
      AppNotification.warning(loc.watchQuotaExhausted);
    } else if (start == WatchSessionStart.earlyAccessRequired) {
      AppNotification.warning(
        'Konten ini memerlukan paket Early Access yang masih aktif.',
      );
    } else {
      AppNotification.error(
        '${loc.watchQuotaUnavailable}. ${loc.watchQuotaUnavailableBody}',
      );
    }
    final navigator = Navigator.of(context);
    if (quotaExhausted) {
      await navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const AndroidWatchQuotaPage()),
      );
      return;
    }
    if (start == WatchSessionStart.earlyAccessRequired &&
        SubscriptionAccess.instance.state.value.visible) {
      await navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const AndroidSubscriptionPage()),
      );
      return;
    }
    navigator.pop();
  }

  Future<void> _claimEpisodeReward(int? positionMs, double speed) async {
    final tracker = _sessionTracker;
    if (tracker == null) return;

    final reward = await tracker.completeSession(
      finalPositionMs: positionMs,
      speed: speed,
    );

    if (!reward.awarded) {
      Logs.player.log('[WATCH] reward denied: ${reward.reason}');
    }
  }

  void _restoreViewport() {
    if (isDesktop ||
        !_routeActive ||
        _isInPip ||
        _backgrounded ||
        _leavingPlayer)
      return;
    _appliedFullscreen = _playerProvider!.fullscreen;
    applyWatchViewportMode(fullscreen: _appliedFullscreen!);
  }

  void _initialize() {
    final dp = _playerDataProvider!;
    final pp = _playerProvider!;
    _appProvider?.setTitlebarColor(AppTokens.background);
    if (controller is FvpWrapper) {
      final audio = _audioProvider;
      if (audio != null) {
        audio.attachPlayer(controller as FvpWrapper);
        audio.addListener(_syncVolume);
        _syncVolume();
      }
    }
    AudioFxService.instance.attachPlayer(controller);
    AudioFxService.instance.autoSelectForContent(dp.contentKind);
    _subtitleSettings = dp.initSubsettings().catchError((Object error) {
      Logs.player.log('[PLAYER] Subtitle preferences unavailable: $error');
    });
    pp.bindPlayback(
      offline: widget.localSource,
      play: () => _playWithFocus(_loadGeneration),
      changeEpisode: _changeEpisode,
      changeServer: _changeServer,
      retry: _retryPlayback,
      onQualitySettled: _qualitySettled,
    );
    if (controller is BetterPlayerWrapper) {
      (controller as BetterPlayerWrapper).onEvent = _onPlayerEvent;
    }
    controller.addListener(_listener);
    final index = dp.state.currentEpIndex;
    _progress.restore(dp, ResumeSession.notifier.value);
    unawaited(_load(index, stream: dp.state.currentStream));
  }

  void _syncVolume() {
    final audio = _audioProvider!;
    if (mounted && !_leavingPlayer) {
      _playerProvider!.syncVolume(audio.isMuted ? 0 : audio.volume);
    }
  }

  void _onPlayerEvent(BetterPlayerEvent event) {
    if (!mounted || _leavingPlayer) return;
    if (event.betterPlayerEventType == BetterPlayerEventType.exception) {
      _handlePlaybackError(
        event.parameters?['exception']?.toString() ??
            event.parameters?.toString(),
      );
    } else if (event.betterPlayerEventType == BetterPlayerEventType.finished) {
      _onFinished();
    }
  }

  bool _current(int generation) =>
      mounted && !_leavingPlayer && generation == _loadGeneration;

  Future<void> _changeEpisode(int index) async {
    final dp = _playerDataProvider!;
    if (widget.localSource || index < 0 || index >= dp.epLinks.length) return;
    if (_loadingEpisode || _playerProvider!.changingQuality) {
      _queuedEpisode = index == (_retryIndex ?? dp.state.currentEpIndex)
          ? null
          : index;
      return;
    }
    if (index == dp.state.currentEpIndex && _isPlayerReady) return;
    await _load(index);
  }

  bool _drainQueuedEpisode() {
    final index = _queuedEpisode;
    if (index == null || _leavingPlayer || !mounted) return false;
    _queuedEpisode = null;
    unawaited(_changeEpisode(index));
    return true;
  }

  void _qualitySettled() {
    if (!mounted || _leavingPlayer || _loadingEpisode) return;
    if (!_drainQueuedEpisode()) _listener();
  }

  Future<void> _changeServer(VideoStream stream) async {
    final dp = _playerDataProvider!;
    if (widget.localSource || !dp.state.streams.contains(stream)) return;
    await _load(dp.state.currentEpIndex, stream: stream);
  }

  Future<void> _retryPlayback() async {
    final dp = _playerDataProvider!;
    await _load(_retryIndex ?? dp.state.currentEpIndex, retry: true);
  }

  Future<void> _load(
    int index, {
    VideoStream? stream,
    bool retry = false,
    bool recovering = false,
  }) async {
    final dp = _playerDataProvider!;
    final pp = _playerProvider!;
    if (!mounted || _leavingPlayer || _loadingEpisode || pp.changingQuality)
      return;
    final gen = ++_loadGeneration;
    final focusLosses = _focusLosses;
    final previous = dp.state.currentStream;
    final changedEpisode = dp.state.currentEpIndex != index;
    final play =
        changedEpisode ||
        !_isPlayerReady ||
        recovering ||
        (controller.isPlaying ?? false) ||
        _finished;
    if (_isPlayerReady) _saveProgress();
    if (changedEpisode) {
      _lastPositionMs = 0;
      _lastDurationMs = 0;
      _countedEpIndex = null;
      _sessionTracker?.dispose();
      _sessionTracker = null;
      _selectedPage = null;
    }
    if (!recovering) {
      _triedStreamUrls.clear();
      _refreshedSources = false;
    }
    _retryIndex = index;
    _resumeOnForeground = false;
    _cancelInteractions();
    _cancelBufferingTimeout();
    _finished = false;
    if (_wasPlaying && !widget.localSource)
      SocialService.instance.setActivity('watching', null);
    _wasPlaying = false;
    _countdownVisible = false;
    _displayedDuration = null;
    _displayedBuffer = null;
    _isSkippingOpOrEd = false;
    setState(() {
      _loadingEpisode = true;
      _isPlayerReady = false;
      isInitiated = false;
    });
    pp.beginLoad(newEpisode: changedEpisode);
    _syncPipAutoEnter();
    _subController.clear();
    try {
      await controller.pause();
      if (!_current(gen)) return;
      unawaited(pp.handleWakelock());
      var streams = dp.state.streams;
      if (widget.localSource) {
        stream = previous;
      } else if (changedEpisode ||
          (retry && index >= 0 && index < dp.epLinks.length)) {
        final resolved = await dp.resolveStreams(index, refresh: retry);
        if (!_current(gen) || _queuedEpisode != null) return;
        if (resolved.isNotEmpty) {
          streams = resolved;
          stream = preferredEpisodeStream(streams, previous);
        } else if (changedEpisode) {
          AppNotification.error(AppLocalizations.of(context).langNoStream);
          return;
        } else {
          stream = previous;
        }
        _refreshedSources =
            retry ||
            !dp.state.preloadStarted ||
            index != dp.state.currentEpIndex + 1;
      } else if (!recovering) {
        stream ??= previous;
      }

      var prepared = false;
      if (stream != null) {
        prepared = await _prepareSource(gen, index, streams, stream);
      }
      if (!_current(gen)) return;
      if (!prepared && !widget.localSource) {
        prepared = await _tryFallbackStream(gen, index, streams);
      }
      if (!_current(gen) || !prepared || _queuedEpisode != null) return;

      final duration = controller.duration ?? 0;
      final percentage = await _progress.resumePercentage(
        dp,
        index,
        enabled:
            !widget.localSource &&
            (currentUserSettings?.resumePlayback ?? true),
      );
      if (!_current(gen)) return;
      dp.lastWatchDuration = percentage;
      final position = _lastPositionMs > 0 && _lastPositionMs < duration
          ? _lastPositionMs
          : (percentage * duration / 100).round();
      if (position > 0 && position < duration) {
        await controller.seekTo(Duration(milliseconds: position));
        if (!_current(gen)) return;
      }
      if (_queuedEpisode != null) return;
      if (!widget.localSource && _sessionTracker == null) {
        final tracker = WatchSessionTracker(
          onStandingDenied: _handleSessionDenied,
          contentId: dp.contentId,
          contentKind: dp.contentKind.name,
          episodeIndex: index,
          totalDurationMs: duration,
        );
        final start = await tracker.startServerSession();
        if (!_current(gen)) {
          tracker.dispose();
          return;
        }
        if (_shouldBlockPlayback(start)) {
          tracker.dispose();
          await _handleSessionDenied(start);
          return;
        }
        _sessionTracker = tracker;
      }
      if (!_current(gen) || _queuedEpisode != null) return;
      _sessionTracker?.onProgressUpdate(
        positionMs: position,
        isPlaying: false,
        speed: pp.state.speed,
      );
      if (play && !_backgrounded && focusLosses == _focusLosses) {
        await _playWithFocus(gen);
        if (!_current(gen)) return;
        if (_backgrounded) await controller.pause();
      }
      if (!_current(gen)) return;
      _resumeOnForeground =
          play && _backgrounded && focusLosses == _focusLosses;
      _retryIndex = null;
      _isPlayerReady = true;
      if (!widget.localSource) {
        unawaited(
          _subtitleSettings.then((_) {
            if (_current(gen) && _isPlayerReady) _loadExternalSubtitles();
          }),
        );
        unawaited(
          dp.getSkipTimesForCurrentEpisode(videoDuration: duration.toDouble()),
        );
      }
    } catch (error) {
      if (!_current(gen)) return;
      Logs.player.log(
        '[PLAYER] Playback transition failed: ${error.runtimeType}',
      );
      AppNotification.error(AppLocalizations.of(context).watchPlaybackFailed);
    } finally {
      if (_current(gen)) {
        setState(() {
          _loadingEpisode = false;
          isInitiated = true;
        });
        if (!_drainQueuedEpisode()) {
          if (_isPlayerReady) {
            _listener();
          } else {
            _failPlayback(pp);
          }
        }
      }
    }
  }

  Future<bool> _prepareSource(
    int gen,
    int index,
    List<VideoStream> streams,
    VideoStream stream,
  ) async {
    final dp = _playerDataProvider!;
    final pp = _playerProvider!;
    final provenance = dp.epLinks.elementAtOrNull(index)?.streamContext;
    if (provenance != null && !stream.canBindTo(provenance)) return false;
    if (!_triedStreamUrls.add(stream.url)) return false;
    dp.selectSource(index, streams, stream);
    try {
      if (!widget.localSource) {
        await dp.extractCurrentStreamQualities();
        if (!_current(gen) || _queuedEpisode != null) return false;
      }
      await controller
          .initiateVideo(
            stream.url,
            offline: widget.localSource,
            headers: stream.customHeaders,
          )
          .timeout(const Duration(seconds: 25));
      if (!_current(gen) || _queuedEpisode != null) return false;
      if (!widget.localSource) {
        final q = dp.getPreferredQualityStreamFromQualities();
        await pp.setQuality(q, dataProvider: dp, initial: true);
        if (!_current(gen)) return false;
      }
      if (controller is BetterPlayerWrapper)
        await controller.setVolume(pp.state.volume);
      if (!_current(gen)) return false;
      if (pp.state.speed != 1) await controller.setSpeed(pp.state.speed);
      if (!_current(gen)) return false;
      return controller.isInitialized == true && !_hasPlaybackError;
    } catch (error) {
      Logs.player.log('[PLAYER] Stream failed: ${error.runtimeType}');
      if (widget.localSource) rethrow;
      return false;
    }
  }

  bool get _hasPlaybackError {
    final player = controller;
    if (player is FvpWrapper) {
      return player.controllerInitialized && player.controller.value.hasError;
    }
    return player is BetterPlayerWrapper &&
        player.controller.videoPlayerController?.value.hasError == true;
  }

  void _listener() {
    if (!mounted || _leavingPlayer || !_isPlayerReady || _loadingEpisode)
      return;

    final playerProvider = _playerProvider;
    final dataProvider = _playerDataProvider;
    if (playerProvider == null || dataProvider == null) return;
    if (playerProvider.changingQuality) return;
    if (_hasPlaybackError) {
      final player = controller;
      _handlePlaybackError(
        player is FvpWrapper
            ? player.controller.value.errorDescription
            : (player as BetterPlayerWrapper)
                  .controller
                  .videoPlayerController
                  ?.value
                  .errorDescription,
      );
      return;
    }
    final isPlaying = controller.isPlaying ?? false;
    if (isPlaying &&
        (_backgrounded || _focus.activeOwner != MediaAudioOwner.video)) {
      unawaited(controller.pause());
      return;
    }
    final buffering = controller.isBuffering ?? false;
    final duration = controller.duration ?? 0;
    final position = controller.position ?? 0;
    final advanced = position > _lastPositionMs;
    if (duration > 0) {
      _lastDurationMs = duration;
      _lastPositionMs = position.clamp(0, duration);
    }
    final countdown =
        Platform.isAndroid &&
        autoNextCountdownSeconds(
              dataProvider,
              playerProvider,
              duration,
              position,
            ) !=
            null;
    if ((countdown && !_countdownVisible) ||
        (_wasPlaying && !isPlaying) ||
        (isPlaying &&
            buffering &&
            playerProvider.state.playerState != PlayerState.buffering)) {
      playerProvider.toggleControlsVisibility(action: true);
    }
    _countdownVisible = countdown;
    _scheduleHide();
    _trackBuffering(
      active: buffering && isPlaying && !_backgrounded,
      advanced: advanced,
    );
    playerProvider.updatePlayState(switch ((isPlaying, buffering)) {
      (false, _) => PlayerState.paused,
      (true, true) => PlayerState.buffering,
      (true, false) => PlayerState.playing,
    });
    final currentPositionInSeconds = _lastPositionMs ~/ 1000;
    final durationInSeconds = _lastDurationMs ~/ 1000;
    final state = dataProvider.state;
    final buffered = controller.buffered;
    final durationChanged = _displayedDuration != durationInSeconds;
    if (state.sliderValue != currentPositionInSeconds ||
        durationChanged ||
        _displayedBuffer != buffered) {
      _displayedDuration = durationInSeconds;
      _displayedBuffer = buffered;
      dataProvider.update(
        state.copyWith(
          currentTimeStamp: getFormattedTime(currentPositionInSeconds),
          maxTimeStamp: durationChanged
              ? getFormattedTime(durationInSeconds)
              : null,
          sliderValue: currentPositionInSeconds,
        ),
      );
    }
    unawaited(playerProvider.handleWakelock());
    _syncPipAutoEnter();
    if (_wasPlaying && !isPlaying) _saveProgress();
    if (_wasPlaying != isPlaying && !widget.localSource) {
      SocialService.instance.setActivity(
        'watching',
        isPlaying ? _playerDataProvider?.showTitle : null,
      );
    }
    _wasPlaying = isPlaying;
    if (duration <= 0) return;
    if (isPlaying && position < duration) _finished = false;
    if (!widget.localSource &&
        isPlaying &&
        !buffering &&
        _progress.checkpointDue(state.currentEpIndex, position)) {
      _saveProgress();
    }
    if (!widget.localSource &&
        position >= duration * WatchHistoryEntry.watchedFraction &&
        !state.preloadStarted &&
        (isPlaying || position >= duration)) {
      _saveProgress();
      unawaited(dataProvider.preloadNextEpisode());
    }
    final speed = playerProvider.state.speed;
    _sessionTracker?.onProgressUpdate(
      positionMs: _lastPositionMs,
      isPlaying: isPlaying && !buffering,
      speed: speed,
    );

    if (_countedEpIndex != dataProvider.state.currentEpIndex &&
        (_sessionTracker?.isLocallyEligible(threshold: 0.85) ?? false) &&
        !(_sessionTracker?.isCompleted ?? true)) {
      _countedEpIndex = dataProvider.state.currentEpIndex;
      unawaited(_claimEpisodeReward(controller.position, speed));
    }

    final player = controller;
    if ((position >= duration && !isPlaying) ||
        (player is FvpWrapper && player.controller.value.isCompleted)) {
      _onFinished();
      return;
    }
    if (!isPlaying ||
        buffering ||
        _isSkippingOpOrEd ||
        !(currentUserSettings?.autoOpEdSkip ?? false))
      return;
    final skip = autoSkipSeconds(
      positionSeconds: currentPositionInSeconds,
      durationMs: duration,
      opening: state.opSkip,
      ending: state.edSkip,
    );
    if (skip != null) unawaited(_skipSegment(playerProvider, skip));
  }

  void _cancelBufferingTimeout() {
    _bufferingTimer?.cancel();
    _bufferingTimer = null;
  }

  void _trackBuffering({required bool active, required bool advanced}) {
    if (!active || advanced) _cancelBufferingTimeout();
    if (!active || _bufferingTimer != null) return;
    _bufferingTimer = Timer(const Duration(seconds: 30), () {
      _bufferingTimer = null;
      if (controller.isBuffering == true && controller.isPlaying == true) {
        _handlePlaybackError('Buffering timed out');
      }
    });
  }

  Future<void> _skipSegment(PlayerProvider player, int seconds) async {
    _isSkippingOpOrEd = true;
    final generation = _loadGeneration;
    try {
      await player.fastForward(seconds);
    } catch (error) {
      Logs.player.log('[PLAYER] Skip failed: $error');
    } finally {
      if (_current(generation)) _isSkippingOpOrEd = false;
    }
  }

  int? _displayedDuration;
  int? _displayedBuffer;

  void _onFinished() {
    if (_finished ||
        !_isPlayerReady ||
        _loadingEpisode ||
        _leavingPlayer ||
        _lastDurationMs <= 0)
      return;
    _finished = true;
    _lastPositionMs = _lastDurationMs;
    _saveProgress();
    final dp = _playerDataProvider!;
    final pp = _playerProvider!;
    if (!_backgrounded && canAutoPlayNext(dp, pp)) {
      unawaited(_changeEpisode(dp.state.currentEpIndex + 1));
    } else {
      unawaited(_finishPlayback());
      pp.toggleControlsVisibility(action: true);
    }
  }

  void _saveProgress() {
    final data = _playerDataProvider;
    if (data == null || widget.localSource || !_isPlayerReady) return;
    _progress.save(data, _lastPositionMs, _lastDurationMs);
  }

  bool _isSkippingOpOrEd = false;

  bool get isDesktop => Platform.isWindows || Platform.isLinux;

  bool get _canHide =>
      mounted &&
      !_leavingPlayer &&
      _routeActive &&
      !_backgrounded &&
      _isPlayerReady &&
      !_countdownVisible &&
      _activePointers.isEmpty &&
      controller.isPlaying == true &&
      controller.isBuffering != true &&
      _playerProvider!.state.controlsVisible;

  void _scheduleHide({bool restart = false}) {
    final canHide = _canHide;
    if (restart || !canHide) {
      _controlsTimer?.cancel();
      _controlsTimer = null;
    }
    if (!canHide || _controlsTimer != null) return;
    _controlsTimer = Timer(Duration(seconds: isDesktop ? 3 : 5), () {
      _controlsTimer = null;
      if (_canHide) _playerProvider!.toggleControlsVisibility(action: false);
    });
  }

  void _endPointer(PointerEvent event) {
    _activePointers.remove(event.pointer);
    _scheduleHide(restart: true);
  }

  void _cancelInteractions() {
    _activePointers.clear();
    _controlsTimer?.cancel();
    _controlsTimer = null;
    _seekOriginMs = null;
    _feedback.reset();
    _endHold();
  }

  void _endHold() {
    if (!spedUp) return;
    spedUp = false;
    _playerProvider!.setSpeed(lastSpeed);
  }

  void _handlePlaybackError(String? message) {
    if (!mounted ||
        _leavingPlayer ||
        !_isPlayerReady ||
        _loadingEpisode ||
        _playerProvider!.changingQuality)
      return;
    _cancelBufferingTimeout();

    final loc = AppLocalizations.of(context);
    final lower = (message ?? '').toLowerCase();
    final is403 =
        lower.contains("403") ||
        lower.contains("source error") ||
        lower.contains("forbidden");
    Logs.player.log(
      is403 ? '[PLAYER] Source denied' : '[PLAYER] Playback failed',
    );
    AppNotification.error(
      is403 ? loc.watchServerDenied403 : loc.watchPlaybackFailed,
    );

    if (widget.localSource) {
      _controlsTimer?.cancel();
      _controlsTimer = null;
      setState(() => _isPlayerReady = false);
      _failPlayback(_playerProvider!);
      return;
    }
    unawaited(
      _load(_playerDataProvider!.state.currentEpIndex, recovering: true),
    );
  }

  void _failPlayback(PlayerProvider player) {
    player.failPlayback();
    unawaited(_finishPlayback());
    unawaited(player.handleWakelock());
  }

  Future<bool> _tryFallbackStream(
    int gen,
    int index,
    List<VideoStream> streams,
  ) async {
    final dp = _playerDataProvider!;
    final loc = AppLocalizations.of(context);
    while (_current(gen) && _queuedEpisode == null) {
      for (final candidate in streams) {
        if (!_current(gen) || _queuedEpisode != null) return false;
        if (_triedStreamUrls.contains(candidate.url)) continue;
        if (await _prepareSource(gen, index, streams, candidate)) {
          if (!_current(gen)) return false;
          AppNotification.info(loc.watchSwitchedToServer(candidate.server));
          return true;
        }
      }
      if (!_current(gen) ||
          _queuedEpisode != null ||
          _refreshedSources ||
          index < 0 ||
          index >= dp.epLinks.length)
        break;
      _refreshedSources = true;
      streams = await dp.resolveStreams(index, refresh: true);
    }
    if (_current(gen) && _queuedEpisode == null) {
      AppNotification.warning(loc.watchNoOtherServers);
    }
    return false;
  }

  Timer? _controlsTimer;

  Timer? pointerHideTimer;

  // This is required to avoid *controller is not initiate error*
  bool isInitiated = false;

  bool _isPlayerReady = false;
  final Set<String> _triedStreamUrls = {};

  void _handleSingleTap() {
    final playerProvider = _playerProvider;
    if (playerProvider == null || !_isPlayerReady) return;
    playerProvider.toggleControlsVisibility();
    _scheduleHide(restart: true);
  }

  void _handleDoubleTap() {
    if (!isDesktop) {
      _playerProvider?.togglePlayback();
      return;
    }
    final playerProvider = _playerProvider;
    final appProvider = _appProvider;
    if (playerProvider == null ||
        appProvider == null ||
        playerProvider.state.pip)
      return;
    appProvider.setFullScreen(!appProvider.isFullScreen);
  }

  bool hidePointer = false;

  bool spedUp = false;

  double lastSpeed = 1.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final playerProvider = context.read<PlayerProvider>();
    final playerDataProvider = context.read<PlayerDataProvider>();
    context.select<PlayerProvider, Object>(
      (player) => (
        player,
        player.fullscreen,
        player.state.pip,
        player.state.controlsVisible,
        player.state.showSubs,
        player.state.playerState == PlayerState.buffering,
        player.state.currentViewMode,
        spedUp ? player.state.speed : null,
      ),
    );
    // The desktop backend can replace its video controller during a quality change.
    context.select<PlayerDataProvider, Object>((data) {
      final backend = controller;
      final video = backend is FvpWrapper ? backend.controller : null;
      return (
        data,
        data.state.currentEpIndex,
        data.state.controlsLocked,
        data.state.currentStream,
        data.state.currentQuality,
        data.state.subsInited ? data.subtitleSettings : null,
        _isPlayerReady && (backend.duration ?? 0) > 0,
        video,
        video?.value.size,
      );
    });

    final youtubeLayout = !isDesktop && !playerProvider.fullscreen && !_isInPip;
    final active = ModalRoute.isCurrentOf(context) ?? true;
    if (_routeActive != active ||
        (!isDesktop &&
            !_isInPip &&
            active &&
            _appliedFullscreen != playerProvider.fullscreen)) {
      _routeActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _leavingPlayer) return;
        if (_routeActive) {
          _restoreViewport();
        } else {
          _appliedFullscreen = null;
          _cancelInteractions();
        }
        _syncPipAutoEnter();
        _scheduleHide(restart: true);
      });
    }

    return ChangeNotifierProvider<SubtitleController>.value(
      value: _subController,
      child: PopScope(
        canPop: !playerProvider.fullscreen || isDesktop,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) {
            playerProvider.setFullscreen(false);
            return;
          }
          _leavePlayer();
        },
        child: Scaffold(
          backgroundColor: youtubeLayout ? palette.background : Colors.black,
          body: _layoutBody(
            youtubeLayout,
            playerDataProvider,
            Listener(
              key: _surfaceKey,
              onPointerDown: (event) {
                _activePointers.add(event.pointer);
                _scheduleHide();
              },
              onPointerUp: _endPointer,
              onPointerCancel: _endPointer,
              onPointerHover: isDesktop
                  ? (_) => _onHover(playerProvider)
                  : null,
              child: MouseRegion(
                cursor: playerProvider.state.controlsVisible || !hidePointer
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.none,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_isPlayerReady) Player(controller),
                    if (_isPlayerReady && playerProvider.state.showSubs)
                      ListenableBuilder(
                        listenable: _subController,
                        builder: (context, _) {
                          final currentStream =
                              playerDataProvider.state.currentStream;
                          final streamSub = currentStream.subtitle;
                          final hasStreamSub =
                              streamSub != null && streamSub.isNotEmpty;
                          final hasParsedSub =
                              _subController.parsedSubtitles.isNotEmpty;

                          if (!hasStreamSub &&
                              !hasParsedSub &&
                              !_subController.isLoading) {
                            return const SizedBox.shrink();
                          }

                          final settings = playerDataProvider.subtitleSettings;
                          final chrome =
                              !_isInPip &&
                              playerProvider.state.controlsVisible &&
                              !playerDataProvider.state.controlsLocked;
                          final insets = MediaQuery.paddingOf(context);
                          return SafeArea(
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final clearance = chrome
                                    ? PlayerChromeLayout.captionClearance(
                                        box.biggest,
                                        insets,
                                      )
                                    : 0.0;
                                return SubViewer(
                                  key: ObjectKey(currentStream),
                                  controller: controller,
                                  subtitleSource: hasParsedSub
                                      ? null
                                      : (hasStreamSub &&
                                                !_subController.isLoading
                                            ? streamSub
                                            : null),
                                  subs: hasParsedSub
                                      ? _subController.parsedSubtitles
                                      : null,
                                  format: SubtitleFormat.fromName(
                                    currentStream.subtitleFormat ??
                                        SubtitleFormat.VTT.name,
                                  ),
                                  headers: currentStream.customHeaders,
                                  isLoading: _subController.isLoading,
                                  settings: settings.copyWith(
                                    bottomMargin: settings.bottomMargin.clamp(
                                      clearance.clamp(0.0, box.maxHeight * .4),
                                      box.maxHeight * .4,
                                    ),
                                  ),
                                  isOffline: widget.localSource,
                                );
                              },
                            ),
                          );
                        },
                      ),
                    if (_isPlayerReady && (!_isInPip || isDesktop))
                      _gestures(playerProvider, playerDataProvider),
                    if (!Platform.isAndroid || !_isInPip) ...[
                      isInitiated
                          ? AnimatedOpacity(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : AppAnimations.fast,
                              opacity: playerProvider.state.controlsVisible
                                  ? 1
                                  : 0,
                              child: Stack(
                                children: [
                                  const IgnorePointer(child: _ControlsScrim()),
                                  IgnorePointer(
                                    ignoring:
                                        !playerProvider.state.controlsVisible,
                                    child: TickerMode(
                                      enabled:
                                          playerProvider.state.controlsVisible,
                                      child: const Controls(),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : (isDesktop)
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 10,
                                    left: 10,
                                  ),
                                  child: IconButton(
                                    onPressed: () => Navigator.pop(context),
                                    icon: const Icon(
                                      Icons.arrow_back,
                                      color: Colors.white,
                                      size: 35,
                                    ),
                                  ),
                                ),
                                const PlayerLoadingWidget(),
                                const SizedBox.shrink(),
                              ],
                            )
                          : SafeArea(
                              child: Stack(
                                children: [
                                  Center(
                                    child: AppLoading(
                                      color: palette.accent,
                                      size: 36,
                                    ),
                                  ),
                                  Align(
                                    alignment: Alignment.topLeft,
                                    child: AppIconButton(
                                      icon: AppIcons.arrowDown01,
                                      color: AppTokens.overlayIcon,
                                      tooltip: AppLocalizations.of(context)
                                          .imGoBack,
                                      onPressed: () =>
                                          Navigator.maybePop(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      if (playerProvider.state.playerState ==
                              PlayerState.buffering &&
                          isInitiated &&
                          (!playerProvider.state.controlsVisible ||
                              playerDataProvider.state.controlsLocked))
                        IgnorePointer(
                          child: Center(
                            child: AppLoading(color: palette.accent, size: 36),
                          ),
                        ),
                      WatchGestureIndicator(
                        feedback: _feedback,
                        heldSpeed: spedUp ? playerProvider.state.speed : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onHover(PlayerProvider player) {
    player.toggleControlsVisibility(action: true);
    _scheduleHide(restart: true);
    if (hidePointer) setState(() => hidePointer = false);
    pointerHideTimer?.cancel();
    pointerHideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => hidePointer = true);
    });
  }

  Future<double> _readBrightness() async {
    try {
      return await ScreenBrightness.instance.application;
    } catch (error) {
      Logs.player.log('[PLAYER] Brightness unavailable: $error');
      return double.nan;
    }
  }

  Future<void> _setBrightness(double value) async {
    if (!value.isFinite) return;
    _brightnessChanged = true;
    _feedback.level(brightness: value);
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(value);
    } catch (error) {
      Logs.player.log('[PLAYER] Brightness change failed: $error');
    }
  }

  Widget _gestures(PlayerProvider player, PlayerDataProvider data) {
    final settings = currentUserSettings;
    final skip = settings?.skipDuration ?? 10;
    final seek = !isDesktop && (settings?.doubleTapToSkip ?? true);
    return GestureOverlay(
      controlsLocked: data.state.controlsLocked,
      enableHoldToSpeedUp:
          !isDesktop && (settings?.enableHoldToSpeedUp ?? true),
      enableLevels: !isDesktop && (settings?.enablePlayerGestures ?? false),
      enableDoubleTap: isDesktop || seek,
      enableSeek: !isDesktop && (controller.duration ?? 0) > 0,
      getInitialBrightness: _readBrightness,
      getInitialVolume: () async => player.state.volume,
      onBrightnessUpdate: _setBrightness,
      onVolumeUpdate: (value) {
        player.updateVolume(value);
        _feedback.level(volume: value);
      },
      onSingleTap: _handleSingleTap,
      onDoubleTapCenter: _handleDoubleTap,
      onDoubleTapLeft: () {
        if (isDesktop) return _handleDoubleTap();
        player.fastForward(-skip);
        _feedback.skip(forward: false);
      },
      onDoubleTapRight: () {
        if (isDesktop) return _handleDoubleTap();
        player.fastForward(skip);
        _feedback.skip(forward: true);
      },
      onSeekStart: () => _seekOriginMs = controller.position,
      onSeekUpdate: (fraction) {
        final origin = _seekOriginMs;
        final duration = controller.duration ?? 0;
        if (origin == null || duration <= 0) return;
        final target = (origin + (fraction * duration.clamp(0, 120000)).round())
            .clamp(0, duration - 1);
        _feedback.seekMs = target;
      },
      onSeekEnd: () {
        final target = _feedback.seekMs;
        if (target != null) player.seekTo(Duration(milliseconds: target));
        _seekOriginMs = null;
        _feedback.seekMs = null;
      },
      onSeekCancel: () {
        _seekOriginMs = null;
        _feedback.seekMs = null;
      },
      onSpeedUpStart: () {
        if (player.state.playerState != PlayerState.playing) return;
        spedUp = true;
        lastSpeed = player.state.speed;
        player.setSpeed((lastSpeed * 2).clamp(2, player.playbackSpeeds.last));
      },
      onSpeedChange: (increase) {
        if (!spedUp) return;
        final speed = player.state.speed;
        player.setSpeed(
          increase
              ? player.playbackSpeeds.firstWhere(
                  (s) => s > speed,
                  orElse: () => speed,
                )
              : player.playbackSpeeds.lastWhere(
                  (s) => s < speed && s >= 2,
                  orElse: () => speed,
                ),
        );
      },
      onSpeedUpEnd: _endHold,
    );
  }

  double _minimizeDrag = 0;
  bool _minimizeDragging = false;

  String _episodeSearchQuery = '';

  Widget _layoutBody(
    bool youtube,
    PlayerDataProvider dataProvider,
    Widget player,
  ) {
    final (isFullScreen, _) = context.select<AppProvider, (bool, int)>(
      (app) => (app.isFullScreen, app.appearanceRevision),
    );
    if (isDesktop && !isFullScreen && !_isInPip) {
      return _buildDesktopLayout(dataProvider, player);
    }

    if (Platform.isAndroid) {
      return AndroidWatchBody(
        youtube: youtube,
        dataProvider: dataProvider,
        player: player,
        onDownload: _downloadCurrent,
        onChangeEpisode: _changeEpisode,
        loadingEpisode: _loadingEpisode,
      );
    }

    if (!youtube) return player;
    final screenHeight = MediaQuery.sizeOf(context).height;
    return AnimatedContainer(
      duration: _minimizeDragging || AppAnimations.disabled(context)
          ? Duration.zero
          : AppAnimations.normal,
      curve: AppAnimations.curve,
      transform: Matrix4.translationValues(0, _minimizeDrag, 0)
        ..scaleByDouble(
          1 - (_minimizeDrag / screenHeight) * 0.12,
          1 - (_minimizeDrag / screenHeight) * 0.12,
          1,
          1,
        ),
      transformAlignment: Alignment.topCenter,
      child: SafeArea(
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart: (details) =>
                  setState(() => _minimizeDragging = true),
              onVerticalDragUpdate: (details) {
                setState(
                  () => _minimizeDrag = (_minimizeDrag + details.delta.dy)
                      .clamp(0.0, screenHeight),
                );
              },
              onVerticalDragEnd: (details) {
                final fling = (details.primaryVelocity ?? 0) > 700;
                if (_minimizeDrag > 140 || fling) {
                  Navigator.of(context).maybePop();
                } else {
                  setState(() {
                    _minimizeDragging = false;
                    _minimizeDrag = 0;
                  });
                }
              },
              onVerticalDragCancel: () => setState(() {
                _minimizeDragging = false;
                _minimizeDrag = 0;
              }),
              child: Container(
                color: Colors.black,
                child: ClipRect(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: screenHeight * .5),
                    child: AspectRatio(aspectRatio: 16 / 9, child: player),
                  ),
                ),
              ),
            ),
            Expanded(
              child: WatchSocialPanel(
                animeId: dataProvider.showId,
                title: dataProvider.showTitle,
                onDownload: _downloadCurrent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _downloadCurrent() {
    final dp = _playerDataProvider;
    if (dp == null) return;
    final stream = dp.state.currentStream;
    final epNumStr =
        "EP ${(dp.state.currentEpIndex + 1).toString().padLeft(2, '0')}";
    DownloadManager().addDownloadTask(
      stream.url,
      "${dp.showTitle} $epNumStr",
      subtitleUrl: stream.subtitle,
      customHeaders: stream.customHeaders ?? const {},
      animeName: dp.showTitle,
      episodeTitle: epNumStr,
      resolution: stream.quality,
      serverName: stream.server,
    );
    AppNotification.info(AppLocalizations.of(context).watchDownloadingEpisode);
  }

  bool _loadingEpisode = false;

  static const _pageSize = 24;

  List<List<int>> _visibleEpisodePages(PlayerDataProvider data) {
    final pages = <List<int>>[];
    for (var i = 0; i < data.epLinks.length; i++) {
      if (data.preferDubs && data.epLinks[i].hasDub != true) continue;
      if (pages.isEmpty || pages.last.length == _pageSize) pages.add(<int>[]);
      pages.last.add(i);
    }
    return pages;
  }

  Widget _buildDesktopLayout(PlayerDataProvider dataProvider, Widget player) {
    final visibleEpList = _episodePages ??= _visibleEpisodePages(dataProvider);
    if (visibleEpList.isNotEmpty) {
      _selectedPage ??= (dataProvider.state.currentEpIndex ~/ _pageSize).clamp(
        0,
        visibleEpList.length - 1,
      );
    }
    final visibleEpisodes = visibleEpList.isEmpty
        ? const <int>[]
        : visibleEpList[_selectedPage!];
    final query = _episodeSearchQuery.toLowerCase();
    final filteredEpisodes = query.isEmpty
        ? visibleEpisodes
        : visibleEpisodes
              .where((index) => 'episode ${index + 1}'.contains(query))
              .toList(growable: false);

    final cardScale = (currentUserSettings?.cardScale ?? 1.0).clamp(0.85, 1.15);
    final layoutScale = (currentUserSettings?.playerLayoutScale ?? 1.0).clamp(
      0.8,
      1.3,
    );
    final double cardBoxHeight = 220.0 * cardScale;
    final double sidebarWidth = (360.0 * layoutScale).clamp(300.0, 440.0);
    final video = AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        children: [
          player,
          if (_loadingEpisode)
            KumaShimmer(
              child: Container(
                color: Colors.black.withValues(alpha: 0.6),
                child: Center(
                  child: AppLoading(color: AppTokens.accent, size: 40),
                ),
              ),
            ),
        ],
      ),
    );
    final social = SizedBox(
      height: 480,
      child: WatchSocialPanel(
        animeId: dataProvider.showId,
        title: dataProvider.showTitle,
        onDownload: _downloadCurrent,
      ),
    );
    final info = _animeInfo;

    return LayoutBuilder(
      builder: (context, constraints) {
        Widget buildEpisodeList() {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header & Controls
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    if (visibleEpList.isNotEmpty)
                      Expanded(
                        flex: 3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: AppTokens.background,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              isExpanded: true,
                              value: _selectedPage,
                              dropdownColor: AppTokens.background,
                              icon: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: AppTokens.textSub,
                              ),
                              items: List.generate(visibleEpList.length, (i) {
                                final first = visibleEpList[i].first + 1;
                                final last = visibleEpList[i].last + 1;
                                return DropdownMenuItem<int>(
                                  value: i,
                                  child: Text(
                                    "Ep $first - $last",
                                    style: TextStyle(
                                      color: AppTokens.text,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                );
                              }),
                              onChanged: (index) {
                                if (index != null)
                                  setState(() => _selectedPage = index);
                              },
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 4,
                      child: TextField(
                        onChanged: (val) =>
                            setState(() => _episodeSearchQuery = val),
                        style: TextStyle(color: AppTokens.text, fontSize: 13),
                        decoration: InputDecoration(
                          hintText: "Cari Episode...",
                          hintStyle: TextStyle(
                            color: AppTokens.textSub,
                            fontSize: 13,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: AppTokens.textSub,
                            size: 18,
                          ),
                          filled: true,
                          fillColor: AppTokens.background,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 0,
                            horizontal: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: AppTokens.accent),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // List
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  itemCount: filteredEpisodes.length,
                  itemBuilder: (context, index) {
                    final ep = filteredEpisodes[index];
                    final epNum = ep + 1;
                    final isActive = ep == dataProvider.state.currentEpIndex;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _changeEpisode(ep),
                          borderRadius: BorderRadius.circular(8),
                          hoverColor: Colors.white.withValues(alpha: 0.05),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: isActive
                                  ? AppTokens.accent.withValues(alpha: 0.15)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isActive
                                    ? AppTokens.accent.withValues(alpha: 0.5)
                                    : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isActive
                                      ? Icons.play_circle_fill_rounded
                                      : Icons.play_circle_outline_rounded,
                                  color: isActive
                                      ? AppTokens.accent
                                      : AppTokens.textSub,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    "Episode $epNum",
                                    style: TextStyle(
                                      color: isActive
                                          ? AppTokens.accent
                                          : AppTokens.text,
                                      fontSize: 14,
                                      fontWeight: isActive
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (isActive)
                                  Icon(
                                    Icons.equalizer_rounded,
                                    color: AppTokens.accent,
                                    size: 16,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        }

        if (constraints.maxWidth < 900) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                video,
                Container(
                  color: AppTokens.layer,
                  child: Column(
                    children: [
                      social,
                      Container(
                        height: 400,
                        margin: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppTokens.layer.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                        child: buildEpisodeList(),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Left: Player & Info
            Expanded(
              flex: 7,
              child: Container(
                color: Colors.black,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      video,
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(color: AppTokens.background),
                        child: social,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Right: Sidebar (Episodes & Recommendations)
            Container(
              width: sidebarWidth,
              decoration: BoxDecoration(
                color: AppTokens.layer,
                border: Border(left: BorderSide(color: AppTokens.stroke)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Fluent Title
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                    child: Row(
                      children: [
                        Icon(
                          Icons.video_library_rounded,
                          color: AppTokens.accent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          "Daftar Episode",
                          style: TextStyle(
                            color: AppTokens.text,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Episode List Panel
                  Expanded(flex: 4, child: buildEpisodeList()),

                  if (info != null &&
                      (info.related.isNotEmpty ||
                          info.recommended.isNotEmpty)) ...[
                    Container(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.05),
                    ),
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (info.related.isNotEmpty)
                              _recommendations(
                                'TERKAIT',
                                info.related,
                                cardBoxHeight,
                              ),
                            if (info.recommended.isNotEmpty) ...[
                              const SizedBox(height: 24),
                              _recommendations(
                                'REKOMENDASI',
                                info.recommended,
                                cardBoxHeight,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _recommendations(
    String title,
    List<DatabaseRelatedRecommendation> items,
    double height,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFluentHeader(title),
        const SizedBox(height: 12),
        SizedBox(
          height: height,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return Cards.animeCard(
                item.id,
                item.title['english'] ?? item.title['romaji'] ?? '',
                item.cover,
                isMobile: true,
                rating: item.rating,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFluentHeader(String title) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          margin: const EdgeInsets.only(right: 8),
          decoration: BoxDecoration(
            color: AppTokens.accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Text(
          title,
          style: TextStyle(
            color: AppTokens.text,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  void _leavePlayer() {
    if (_leavingPlayer) return;
    _saveProgress();
    _leavingPlayer = true;
    _loadGeneration++;
    _playerProvider?.unbindPlayback();
    _controlsTimer?.cancel();
    _cancelBufferingTimeout();
    if (!isDesktop) restoreAppViewport();
    if (_brightnessChanged) {
      unawaited(
        ScreenBrightness.instance.resetApplicationScreenBrightness().catchError(
          (Object error) {
            Logs.player.log('[PLAYER] Brightness reset failed: $error');
          },
        ),
      );
    }
    _sessionTracker?.dispose();
    _sessionTracker = null;
    _pipAutoEnterArmed = false;
    unawaited(setPipAutoEnterEnabled(false));
    unawaited(_finishPlayback());
    if (isDesktop && _appProvider?.isFullScreen == true) {
      unawaited(_appProvider?.setFullScreen(false));
    }
  }

  @override
  void dispose() {
    if (!widget.localSource)
      SocialService.instance.setActivity('watching', null);
    _leavePlayer();
    _focus.unregisterVideoPauser(_pauseForMusic);
    _subController.removeListener(_onSubtitleError);
    _subController.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _appProvider?.setTitlebarColor(null);
    });
    if (controller is FvpWrapper) {
      _audioProvider?.removeListener(_syncVolume);
      _audioProvider?.detachPlayer();
    }
    AudioFxService.instance.detachPlayer(controller);
    unawaited(_pipSubscription?.cancel());
    controller.removeListener(_listener);
    controller.dispose();
    pointerHideTimer?.cancel();
    _feedback.dispose();

    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class _ControlsScrim extends StatelessWidget {
  const _ControlsScrim();

  @override
  Widget build(BuildContext context) {
    const colors = [Color.fromARGB(220, 0, 0, 0), Colors.transparent];
    const stops = [0.0, 0.7];
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: stops,
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            stops: stops,
          ),
        ),
        child: SizedBox.expand(),
      ),
    );
  }
}
