import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/music/services/music_badge_tracker.dart';
import 'package:kumaanime/core/music/services/music_history_service.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/features/music/controllers/music_preferences.dart';
import 'package:kumaanime/features/music/controllers/music_queue_controller.dart';
import 'package:kumaanime/features/music/services/music_taste.dart';
import 'package:kumaanime/features/music/services/playlist_details.dart';

enum _PlaybackState { paused, loading, playing, failed, ended }

/// The only playback state observed by the dock, full player, queue and library.
/// Transport callbacks belong to one visible IFrame. A separate intent revision
/// invalidates pending focus/close work even when resuming the same frame.
class MusicController extends ChangeNotifier {
  MusicController({
    MusicPlayback? playback,
    Box? storage,
    MusicRepository? repository,
  }) : _storage = storage ?? Hive.box(HiveBox.kumaanime.boxName),
       repository = repository ?? MusicRepository(),
       _playback =
           playback ??
           (Platform.isAndroid
               ? AndroidMusicPlayback()
               : Platform.isIOS
               ? NativeMusicPlayback()
               : null) {
    _library = MusicLibraryStore(_storage);
    _badges = MusicBadgeTracker(_storage);
    _listening = MusicHistoryService(_library, _save);
    _playlists = _library.readPlaylists();
    taste = MusicTaste(_storage);
    playlistDetails = MusicPlaylistDetails(_storage);
    preferences = MusicPreferences(_storage, _library.save);
    _lastNetwork = _networkSettings;
    _resumeEnabled = preferences.resumeSession;
    _pauseOnDisconnect = preferences.pauseOnDisconnect;
    preferences.addListener(_preferencesChanged);
    addListener(_publishListening);
    _configureCache();
    final savedAutoplay = _storage.get('music.autoplay');
    if (savedAutoplay is bool) _autoplay = savedAutoplay;
    final savedStyle = _storage.get('music.playerStyle');
    if (savedStyle is String) {
      _playerStyle = MusicPlayerStyle.values.firstWhere(
        (s) => s.name == savedStyle,
        orElse: () => MusicPlayerStyle.classic,
      );
    }
    final savedBg = _storage.get('music.backgroundStyle');
    if (savedBg is String) {
      _backgroundStyle = MusicBackgroundStyle.values.firstWhere(
        (s) => s.name == savedBg,
        orElse: () => MusicBackgroundStyle.mesh,
      );
    }
    if (_resumeEnabled) _restoreSession();
    position.addListener(_trackProgress);
    _focus
      ..registerMusicPauser(_pauseForFocus, onReplace: _retire)
      ..registerMusicResume(null);
    if (_playback != null || Platform.isMacOS) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
      _lifecycle = AppLifecycleListener(onStateChange: _lifecycleChanged);
      _subscription = _playback?.events.listen(
        _update,
        onError: _platformError,
      );
    }
  }

  final Box _storage;
  final MusicRepository repository;
  late final MusicLibraryStore _library;
  late final MusicBadgeTracker _badges;
  late final MusicHistoryService _listening;
  late final MusicPreferences preferences;
  late final MusicTaste taste;
  late final MusicPlaylistDetails playlistDetails;
  final _queue = MusicQueueController();
  final _focus = MediaAudioCoordinator.instance;
  final MusicPlayback? _playback;
  StreamSubscription<Map>? _subscription;
  AppLifecycleListener? _lifecycle;
  bool _foreground = true;
  bool _disposed = false;
  bool _offline = false;
  bool _recoverOnReconnect = false;
  bool _waitingForRelated = false;
  late (int, bool, bool, bool) _lastNetwork;
  late bool _resumeEnabled;
  late bool _pauseOnDisconnect;
  bool? _metered;
  bool? _wifi;
  int _lastCheckpoint = 0;
  int? _nativeFocus;
  List<double> _videoSpeeds = const [];
  double _videoSpeed = 1;
  late final Map<String, List<MusicTrack>> _playlists;
  List<MusicTrack> get favorites => _listening.favorites;
  List<MusicTrack> get history => _listening.history;
  Map<String, int> get playCounts => _listening.playCounts;
  Map<String, List<MusicTrack>> get playlists => _playlists;
  int _playlistsRevision = 0;
  int get playlistsRevision => _playlistsRevision;
  int get tasteRevision => _listening.revision;
  int _queueRevision = 0;
  int get queueRevision => _queueRevision;
  List<MusicTrack> get queue => _queue.items;
  int get index => _queue.index;
  int get repeat => _queue.repeat;
  bool get shuffle => _queue.shuffle;
  MusicTrack? get current => _queue.current;
  bool get hasUpcoming => _queue.hasUpcoming;

  final position = ValueNotifier<int>(0);
  final sleepTimer = ValueNotifier<SleepTimerState>(SleepTimerState.idle);
  final lyricsNotifier = ValueNotifier<LyricsData?>(null);
  final lyricsLoadingNotifier = ValueNotifier<bool>(false);
  final relatedNotifier = ValueNotifier<List<MusicTrack>>(const []);
  final relatedLoadingNotifier = ValueNotifier<bool>(false);

  int duration = 0;
  _PlaybackState _state = _PlaybackState.paused;
  bool get playing => _state == _PlaybackState.playing;
  bool get loading => _state == _PlaybackState.loading;
  bool get failed => _state == _PlaybackState.failed;
  bool get _ended => _state == _PlaybackState.ended;
  bool get _wantsPlay => playing || loading;
  bool storageFailed = false;
  final _pendingSettings = <String, _PendingSetting>{};
  Future<bool>? _clearingHistory;
  bool _autoplay = true;
  int _intent = 0;
  int _contextId = 0;
  bool _started = false;
  bool _needsMetadata = false;
  int _lyricsRequest = 0;
  int _videoRequest = DateTime.now().microsecondsSinceEpoch;
  int _presentedRequest = 0;
  bool _radio = false;
  bool _videoCanAttach = false;
  bool _videoReady = false;
  bool _awaitingPause = false;
  bool _interrupted = false;
  bool _videoExternal = false;
  YouTubePlayback? _video;
  Future<void>? _closingVideo;
  Future<void>? _pausingVideo;
  bool _playingFrame = false;
  bool _frameAllowed = false;
  (int, int, int)? _frameStart;
  Timer? _watchdog;
  static const _loadLimit = Duration(seconds: 20);
  int _lyricsOffsetMs = 0;
  MusicPlayerStyle _playerStyle = MusicPlayerStyle.classic;
  MusicBackgroundStyle _backgroundStyle = MusicBackgroundStyle.blur;
  Timer? _sleepTicker;
  DateTime? _sleepEndsAt;
  Duration _sleepTotalDuration = Duration.zero;

  void _publishListening() {
    if (!_focus.isMusicClient(_pauseForFocus)) return;
    final track = current;
    SocialService.instance.setActivity(
      'listening',
      playing && track != null && !track.madeForKids ? track.title : null,
    );
  }

  Duration get sleepDuration => _sleepTotalDuration;
  (int, bool, bool, bool) get _networkSettings => (
    preferences.cacheLimit,
    preferences.dataSaver,
    preferences.meteredSaver,
    preferences.wifiSaver,
  );

  void _lifecycleChanged(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (foreground) {
      _configureCache();
    } else {
      hideVideo(_videoRequest);
    }
  }

  void _preferencesChanged() {
    if (_lastNetwork != _networkSettings) {
      _lastNetwork = _networkSettings;
      _configureCache();
    }
    if (_resumeEnabled != preferences.resumeSession) {
      _resumeEnabled = preferences.resumeSession;
      if (_resumeEnabled) {
        _saveQueue();
      } else {
        _save('session', const <String, Object>{});
        _save('queue', const <Map>[]);
      }
    }
    if (!preferences.windDown && sleepTimer.value.windDownFactor > 0) {
      final state = sleepTimer.value;
      sleepTimer.value = SleepTimerState(
        active: true,
        remaining: state.remaining,
        endOfTrack: state.endOfTrack,
      );
      unawaited(_setVolume(1));
    }
    if (_pauseOnDisconnect != preferences.pauseOnDisconnect) {
      _pauseOnDisconnect = preferences.pauseOnDisconnect;
      if (_nativeFocus != null) unawaited(_acquireNative(_intent));
    }
    if (_videoReady) _applyVideoSpeed();
  }

  void _configureCache() {
    final (limit, save, metered, wifi) = _networkSettings;
    final reduce =
        Platform.isAndroid &&
        ((metered && _metered != false) || (wifi && _wifi != false));
    repository.configureCache(maxEntries: limit, dataSaver: save || reduce);
  }

  int get cacheEntries => repository.cacheEntries;

  Future<void> clearMusicCache() async {
    repository.clearCache();
    notifyListeners();
  }

  List<double> get speeds => _videoSpeeds;
  double get speed => _videoSpeed;

  void setSpeed(double rate) {
    if (!speeds.contains(rate)) return;
    preferences.speed = rate;
  }

  void videoRates(YouTubePlayback player, List<double> rates) {
    if (!identical(player, _video) || _disposed) return;
    final available = rates.where((v) => v >= .25 && v <= 2).toSet().toList()
      ..sort();
    if (listEquals(_videoSpeeds, available)) return;
    _videoSpeeds = List.unmodifiable(available);
    if (_videoReady) _applyVideoSpeed();
    notifyListeners();
  }

  void videoRateChanged(YouTubePlayback player, double rate) {
    if (!identical(player, _video) ||
        !_videoReady ||
        !_videoSpeeds.contains(rate))
      return;
    _videoSpeed = rate;
    preferences.speed = rate;
    notifyListeners();
  }

  void _applyVideoSpeed() {
    final rate = preferences.speed;
    if (!_videoSpeeds.contains(rate) || _videoSpeed == rate) return;
    final player = _video;
    if (player is MusicRatePlayback) {
      unawaited(
        _videoCommand((_) => (player as MusicRatePlayback).setRate(rate)),
      );
    }
  }

  void _restoreSession() {
    final tracks = _library.readTracks('queue');
    if (tracks.isEmpty) return;
    final session = _library.readSession(tracks);
    if (session == null || tracks[session.index].madeForKids) return;
    _queue.restore(tracks, session);
    duration = session.duration;
    _lastCheckpoint = position.value = session.position;
    _loadOffset();
    _needsMetadata = true;
    _started =
        history.isNotEmpty && MusicHistoryService.same(history.first, current!);
  }

  void _trackProgress() {
    if (_resumeEnabled &&
        current?.madeForKids == false &&
        (position.value - _lastCheckpoint).abs() >= 5000) {
      _checkpoint();
    }
  }

  void _checkpoint() {
    if (!_resumeEnabled || _disposed || !_storage.isOpen) return;
    final track = current;
    _lastCheckpoint = position.value;
    _save('session', <String, Object>{
      if (track != null && !track.madeForKids) ...{
        'id': track.id,
        'provider': track.provider,
        'position': _ended ? 0 : position.value,
        'duration': duration,
        'shuffle': shuffle,
        'repeat': repeat,
        'clearedUpcoming': _queue.clearedUpcoming,
        ..._queue.order,
      },
    });
  }

  void _saveQueue() {
    _queueRevision++;
    if (!_resumeEnabled) return;
    _save('queue', [
      for (final track in queue)
        if (!track.madeForKids) track.toMap(),
    ]);
    _checkpoint();
  }

  bool get autoplay => _autoplay;
  int get lyricsOffsetMs => _lyricsOffsetMs;
  MusicPlayerStyle get playerStyle => _playerStyle;
  MusicBackgroundStyle get backgroundStyle => _backgroundStyle;

  List<MusicTrack> speedDial([List<MusicTrack> fallbackTrending = const []]) =>
      MusicRecommendationEngine.buildSpeedDial(
        history: history,
        favorites: favorites,
        playCounts: playCounts,
        fallbackTrending: fallbackTrending,
        taste: taste,
      );

  void _save(String key, Object value) {
    unawaited(_persist(key, value));
  }

  Future<bool> _persist(String key, Object value) async {
    try {
      await _library.save(key, value);
      return true;
    } on HiveError {
      _storageError();
    } on IOException {
      _storageError();
    }
    return false;
  }

  void _storageError() {
    if (_disposed || storageFailed) return;
    storageFailed = true;
    notifyListeners();
  }

  Future<void> _saveSetting<T extends Object>(
    String key,
    T previous,
    T next,
    void Function(T) restore,
  ) async {
    final pending = _pendingSettings.putIfAbsent(
      key,
      () => _PendingSetting(previous),
    );
    final revision = ++pending.revision;
    final value = next is Enum ? next.name : next;
    final saved = await _persist(key, value);
    if (_disposed) return;
    if (saved && revision > pending.confirmedRevision) {
      pending.confirmed = next;
      pending.confirmedRevision = revision;
    }
    if (revision != pending.revision) return;
    _pendingSettings.remove(key);
    if (!saved) {
      restore(pending.confirmed as T);
      notifyListeners();
    }
  }

  int get videoRequest => _videoRequest;
  bool get videoCanAttach => _videoCanAttach;
  bool get needsVideoPresentation =>
      _videoCanAttach && _presentedRequest != _videoRequest;
  bool get videoExternal => _videoExternal;
  void videoPresented() => _presentedRequest = _videoRequest;

  void _transition(_PlaybackState state, {Duration timeout = _loadLimit}) {
    _watchdog?.cancel();
    if (state != _PlaybackState.playing) _badges.interrupt();
    _state = state;
    if (loading) {
      _watchdog = Timer(timeout, _failure);
    } else if (playing) {
      var last = position.value;
      _watchdog = Timer.periodic(_loadLimit, (_) {
        if (last == position.value) {
          _failure();
        } else {
          last = position.value;
        }
      });
    }
  }

  bool get _active =>
      !_disposed && _foreground && _focus.isMusicClient(_pauseForFocus);
  bool get _ownsFocus => _active && _focus.activeOwner == MediaAudioOwner.music;
  bool _valid(int intent) => _active && _intent == intent && _wantsPlay;

  void _failure() {
    if (_disposed || current == null || failed) return;
    _recoverOnReconnect =
        _offline &&
        !_videoExternal &&
        _wantsPlay &&
        _ownsFocus &&
        _video != null;
    _intent++;
    _waitingForRelated = false;
    _transition(_PlaybackState.failed);
    _checkpoint();
    unawaited(_closeVideo());
    _releaseFocus();
    notifyListeners();
  }

  void _platformError(Object error) {
    if (!_disposed && _nativeFocus != null) _failure();
  }

  Future<void> _acquireNative(int intent) async {
    final bridge = _playback;
    if (bridge == null) return;
    _nativeFocus = _videoRequest;
    try {
      await bridge
          .send('acquireFocus', {
            'request': _videoRequest,
            'pauseOnDisconnect': _pauseOnDisconnect,
          })
          .timeout(_loadLimit);
    } on Exception {
      if (_valid(intent)) _failure();
    }
  }

  void _releaseFocus() {
    _frameStart = null;
    _frameAllowed = _playingFrame = false;
    if (_focus.isMusicClient(_pauseForFocus))
      _focus.release(MediaAudioOwner.music);
    final request = _nativeFocus;
    if (request == null) return;
    _nativeFocus = null;
    unawaited(_releaseNative(request));
  }

  Future<void> _releaseNative(int request) async {
    try {
      await _playback!
          .send('releaseFocus', {'request': request})
          .timeout(_loadLimit);
    } on Exception catch (error) {
      debugPrint('Music focus release failed: ${error.runtimeType}');
    }
  }

  void _update(Map event) {
    if (_disposed) return;
    if (event['metered'] is bool && event['wifi'] is bool) {
      _metered = event['metered'];
      _wifi = event['wifi'];
      _configureCache();
    }
    if (event['online'] case final bool online) {
      _offline = !online;
      if (online && _recoverOnReconnect) {
        _recoverOnReconnect = false;
        if (_active && failed && _focus.activeOwner == MediaAudioOwner.none) {
          unawaited(toggle());
        }
      }
    }
    if (_nativeFocus == null || event['request'] != _nativeFocus) return;
    final command = event['youtubeCommand'];
    if (command == 'interruptionBegan' ||
        (command == 'disconnected' && _pauseOnDisconnect)) {
      unawaited(_pause(interrupted: true));
    }
  }

  Future<void> _videoCommand(
    Future<void> Function(YouTubePlayback) send,
  ) async {
    final player = _video;
    if (player == null || !_videoReady) return;
    final intent = _intent;
    try {
      await send(player).timeout(_loadLimit);
    } on Exception {
      if (identical(player, _video) && _intent == intent) _failure();
    }
  }

  Future<void>? _closeVideo() {
    _videoCanAttach = _videoReady = _playingFrame = false;
    _videoSpeeds = const [];
    _videoSpeed = 1;
    final player = _video;
    if (player == null) return _closingVideo;
    _video = null;
    return _closingVideo = _detach(player)
        .whenComplete(() => _closingVideo = null);
  }

  Future<void> _detach(YouTubePlayback player) async {
    try {
      await player.close();
    } on Exception catch (error) {
      // Closing an already-destroyed platform view cannot revive its document.
      debugPrint('Music frame detached: ${error.runtimeType}');
    }
  }

  bool attachVideo(int request, YouTubePlayback player) {
    if (!_ownsFocus ||
        !_videoCanAttach ||
        !_wantsPlay ||
        request != _videoRequest ||
        _video != null)
      return false;
    _video = player;
    _transition(_PlaybackState.loading, timeout: const Duration(seconds: 40));
    videoPresented();
    return true;
  }

  void videoUnavailable(int request, {bool external = false}) {
    if (request != _videoRequest || !_videoCanAttach || _disposed) return;
    _videoExternal = external;
    _failure();
  }

  /// Route exit, screen lock and backgrounding are terminal for this frame,
  /// including reconnect and delayed related-track continuation.
  void hideVideo(int request, {YouTubePlayback? player}) {
    if (_disposed ||
        request != _videoRequest ||
        current == null ||
        (player != null && !identical(player, _video)))
      return;
    _intent++;
    _recoverOnReconnect = _waitingForRelated = false;
    if (_wantsPlay) _transition(_PlaybackState.paused);
    if (_focus.isMusicClient(_pauseForFocus)) _checkpoint();
    unawaited(_closeVideo());
    _releaseFocus();
    notifyListeners();
  }

  void videoReady(YouTubePlayback player) {
    if (!identical(player, _video) || !_active || _videoReady) return;
    _videoReady = true;
    if (!_wantsPlay || !_ownsFocus || !_frameAllowed) return;
    _applyVideoSpeed();
    if (sleepTimer.value.windDownFactor > 0) {
      _applyFade(sleepTimer.value.windDownFactor);
    }
    _transition(_PlaybackState.loading);
    if (position.value > 0) {
      final target = position.value;
      unawaited(_videoCommand((video) => video.seek(target)));
    }
    unawaited(_videoCommand((video) => video.play()));
  }

  void videoUpdate(YouTubePlayback player, int state, int offset, int total) {
    if (!identical(player, _video) || !_videoReady || _disposed || failed)
      return;
    if (!_active ||
        _focus.musicBlocked ||
        _interrupted ||
        _ended ||
        _awaitingPause) {
      if (state == 1) unawaited(_videoCommand((video) => video.pause()));
      if (state == 2) _awaitingPause = false;
      return;
    }
    if (!_wantsPlay) {
      if (state == 1) {
        // The official player has its own controls. Reclaim audio only after
        // a confirmed pause, never after an interruption or a route exit.
        unawaited(_resumeFromFrame(player, offset, total));
      } else if (state == 2 && duration > 0) {
        position.value = offset.clamp(0, duration);
      }
      return;
    }
    if (_frameStart != null) {
      // A visible iframe can report PLAYING repeatedly before the platform
      // confirms audio focus. Commit only its latest, still-playing sample.
      if (state == 1 || state == 3) _frameStart = (state, offset, total);
      if (state == 0 || state == 2) {
        _intent++;
        _transition(_PlaybackState.paused);
        _releaseFocus();
        notifyListeners();
      }
      return;
    }
    if (!_ownsFocus || !_frameAllowed) {
      if (state == 1) unawaited(_videoCommand((video) => video.pause()));
      if (state == 2 && !_frameAllowed) unawaited(pause());
      return;
    }
    final was = (_state, duration);
    if (total > 0) duration = total;
    if (state == 0) {
      if (!_playingFrame) return;
      _finish();
      return;
    }
    if (state != 1 && state != 2 && state != 3) return;
    final next = duration > 0 ? offset.clamp(0, duration) : max(0, offset);
    final progressed = next > position.value;
    if (state == 1 && _canRecord(current!)) {
      _badges.sample(current, _contextId, next, speed);
    } else {
      _badges.interrupt();
    }
    // A cold IFrame reports zero while buffering even with a saved start time.
    if (state != 3 || progressed) position.value = next;
    if (state == 1 && !playing) {
      _playingFrame = true;
      _transition(_PlaybackState.playing);
      if (!_started) {
        _started = true;
        if (_canRecord(current!)) _listening.record(current!);
      }
      _maybeTriggerAutoplay();
    } else if (state == 2) {
      _intent++;
      _transition(_PlaybackState.paused);
      _checkpoint();
      _releaseFocus();
    } else if (state == 3 && (!loading || progressed)) {
      _transition(_PlaybackState.loading);
    }
    _checkEndOfTrackWindDown();
    if (was != (_state, duration)) notifyListeners();
  }

  Future<void> _resumeFromFrame(
    YouTubePlayback player,
    int offset,
    int total,
  ) async {
    final intent = ++_intent;
    _frameStart = (1, offset, total);
    _transition(_PlaybackState.loading);
    final claim = _claim(intent);
    notifyListeners();
    if (!await claim || !_valid(intent) || !_ownsFocus) return;
    final sample = _frameStart!;
    _frameStart = null;
    _frameAllowed = true;
    videoUpdate(player, sample.$1, sample.$2, sample.$3);
  }

  bool _canRecord(MusicTrack track) =>
      preferences.listenHistory && !track.madeForKids;

  void _loadOffset() {
    final track = current!;
    final saved = _storage.get('music.offset.${track.provider}.${track.id}');
    _lyricsOffsetMs = saved is int ? saved.clamp(-5000, 5000) : 0;
  }

  void _loadMetadata() {
    _needsMetadata = false;
    unawaited(_loadLyrics(forceRefresh: false));
    unawaited(_loadRelated(_contextId, current!));
  }

  Future<void> refreshRelated() async {
    final track = current;
    if (track == null || _disposed || relatedLoadingNotifier.value) return;
    await _loadRelated(_contextId, track, refresh: true);
  }

  Future<void> _loadRelated(
    int context,
    MusicTrack track, {
    bool refresh = false,
  }) async {
    relatedLoadingNotifier.value = true;
    try {
      final tracks = await repository
          .fetchRelatedSongs(track, refresh: refresh)
          .timeout(_loadLimit);
      if (_disposed || _contextId != context) return;
      relatedNotifier.value = tracks;
      if (_queue.clearedUpcoming || !_active) return;
      if (_waitingForRelated &&
          _ended &&
          _video != null &&
          _autoplay &&
          repeat == 0 &&
          _focus.activeOwner == MediaAudioOwner.none) {
        if (_extendQueue(8, automatic: true)) _advance();
      } else if (_radio) {
        _extendQueue(15, automatic: false);
      } else {
        _maybeTriggerAutoplay();
      }
    } on Exception {
      // Optional recommendations must not interrupt the selected playlist.
    } finally {
      if (!_disposed && _contextId == context) {
        _waitingForRelated = false;
        relatedLoadingNotifier.value = false;
      }
    }
  }

  bool get _mayAutoplay =>
      _autoplay &&
      !_queue.clearedUpcoming &&
      repeat == 0 &&
      !sleepTimer.value.endOfTrack &&
      !hasUpcoming;

  void _maybeTriggerAutoplay() {
    if (_mayAutoplay && playing && _ownsFocus) _extendQueue(8, automatic: true);
  }

  bool _extendQueue(int limit, {required bool automatic}) {
    if (relatedNotifier.value.isEmpty) return false;
    final tracks = MusicRecommendationEngine.queueRecommendations(
      current: current!,
      queue: queue,
      related: relatedNotifier.value,
      taste: taste,
    );
    if (!_queue.appendAll(tracks.take(limit), automatic: automatic))
      return false;
    _queueChanged();
    return true;
  }

  Future<void> start(List<MusicTrack> tracks, int at) async {
    if (_disposed || !_queue.replace(tracks, at: at)) return;
    await _select(replaced: true);
  }

  Future<void> playCollection(
    List<MusicTrack> tracks, {
    bool shuffled = false,
  }) async {
    if (_disposed || !_queue.replace(tracks, shuffled: shuffled)) return;
    await _select(replaced: true);
  }

  Future<void> startRadio(MusicTrack seed) async {
    if (_disposed || !_queue.replace([seed], at: 0)) return;
    await _select(replaced: true, radio: true);
  }

  Future<void> _select({bool replaced = false, bool radio = false}) async {
    _contextId++;
    _started = false;
    _radio = radio;
    _transition(_PlaybackState.paused);
    _releaseFocus();
    unawaited(_closeVideo());
    duration = current!.seconds * 1000;
    _lastCheckpoint = 0;
    position.value = 0;
    _loadOffset();
    if (sleepTimer.value.endOfTrack && sleepTimer.value.windDownFactor > 0) {
      sleepTimer.value = const SleepTimerState(active: true, endOfTrack: true);
    }
    lyricsNotifier.value = null;
    relatedNotifier.value = const [];
    if (replaced) {
      _saveQueue();
    } else {
      _checkpoint();
    }
    _loadMetadata();
    await _begin();
  }

  Future<void> _begin() async {
    final intent = ++_intent;
    _recoverOnReconnect = _waitingForRelated = false;
    _interrupted = _awaitingPause = _videoExternal = false;
    if (!_active || _focus.activeOwner == MediaAudioOwner.interrupted) {
      _transition(_PlaybackState.paused);
      _interrupted = true;
      notifyListeners();
      return;
    }
    if (_video == null) _videoRequest++;
    _transition(_PlaybackState.loading);
    final claim = _claim(intent);
    notifyListeners();
    if (!await claim || !_valid(intent) || !_ownsFocus) return;
    _frameAllowed = true;
    if (_video == null) {
      _videoCanAttach = true;
      notifyListeners();
    } else if (_videoReady) {
      await _videoCommand((video) => video.play());
    }
  }

  Future<bool> _claim(int intent) async {
    try {
      await _focus.claimForMusic().timeout(_loadLimit);
      await _pausingVideo;
      await _closingVideo?.timeout(_loadLimit);
    } on TimeoutException {
      if (_valid(intent)) _failure();
      return false;
    }
    if (!_valid(intent)) return false;
    if (!_ownsFocus) {
      if (_focus.activeOwner == MediaAudioOwner.none) {
        _failure();
      } else {
        await _pause(interrupted: true);
      }
      return false;
    }
    await _acquireNative(intent);
    return _valid(intent) && _ownsFocus;
  }

  Future<void> stop() async {
    if (_disposed) return;
    _intent++;
    _contextId++;
    _recoverOnReconnect = _waitingForRelated = _needsMetadata = false;
    _videoExternal = false;
    _transition(_PlaybackState.paused);
    final closing = _closeVideo();
    _releaseFocus();
    _queue.clear();
    cancelSleepTimer();
    position.value = duration = 0;
    _saveQueue();
    lyricsNotifier.value = null;
    relatedNotifier.value = const [];
    lyricsLoadingNotifier.value = relatedLoadingNotifier.value = false;
    notifyListeners();
    await closing;
  }

  Future<void> pause() => _pause(interrupted: false);

  Future<void> _retire() async {
    hideVideo(_videoRequest);
    await _closingVideo;
  }

  Future<void> _pauseForFocus() async {
    await _pause(interrupted: true);
    await _closingVideo;
  }

  Future<void> _pause({required bool interrupted}) async {
    if (_disposed) return;
    _intent++;
    _recoverOnReconnect = _waitingForRelated = false;
    if (interrupted) _interrupted = true;
    if (!_wantsPlay) {
      await _pausingVideo;
      return;
    }
    _awaitingPause = true;
    _transition(_PlaybackState.paused);
    if (!_videoReady) unawaited(_closeVideo());
    _checkpoint();
    final pausing = _pausingVideo = _silenceFrame();
    _releaseFocus();
    notifyListeners();
    await pausing;
    if (identical(_pausingVideo, pausing)) _pausingVideo = null;
  }

  Future<void> _silenceFrame() async {
    final player = _video;
    if (player == null || !_videoReady) return;
    try {
      await player.pause().timeout(const Duration(seconds: 3));
    } on Exception {
      if (identical(player, _video)) _failure();
    }
  }

  Future<void> toggle() async {
    if (_disposed || current == null) return;
    if (_wantsPlay) return pause();
    if (_ended) return _select();
    if (_needsMetadata) _loadMetadata();
    await _begin();
  }

  void _finish() {
    if (_started && _canRecord(current!)) taste.complete(current!);
    _transition(_PlaybackState.ended);
    _playingFrame = false;
    position.value = duration;
    _checkpoint();
    _releaseFocus();
    if (sleepTimer.value.endOfTrack) {
      cancelSleepTimer();
      return;
    }
    if (repeat == 1) {
      unawaited(_select());
      return;
    }
    if (_mayAutoplay) {
      _extendQueue(8, automatic: true);
      _waitingForRelated = !hasUpcoming && relatedLoadingNotifier.value;
    }
    if (repeat == 2 || hasUpcoming) {
      _advance();
    } else {
      notifyListeners();
    }
  }

  void _advance() {
    if (!_active ||
        !_ended ||
        _video == null ||
        _interrupted ||
        _focus.activeOwner != MediaAudioOwner.none)
      return;
    _queue.next();
    unawaited(_select());
  }

  void _recordSkip(MusicTrack previous) {
    if (_started &&
        !_ended &&
        _canRecord(previous) &&
        !identical(previous, current)) {
      taste.skip(previous);
    }
  }

  Future<void> next() async {
    final previous = current;
    if (_disposed || previous == null) return;
    _queue.next();
    _recordSkip(previous);
    await _select();
  }

  Future<void> previous() async {
    final track = current;
    if (_disposed || track == null) return;
    if (!failed && !_ended && position.value > 3500) return seek(0);
    _queue.previous();
    _recordSkip(track);
    await _select();
  }

  Future<void> skipTo(int at) async {
    final previous = current;
    if (_disposed || previous == null || !_queue.skipTo(at)) return;
    _recordSkip(previous);
    await _select();
  }

  Future<void> seek(int ms) async {
    if (_disposed || current == null || failed || duration <= 0) return;
    final target = ms.clamp(0, duration);
    if (_ended) {
      _transition(_PlaybackState.paused);
      _waitingForRelated = false;
      _interrupted = true;
    }
    _badges.interrupt();
    position.value = target;
    _checkpoint();
    if (_videoReady) await _videoCommand((video) => video.seek(target));
  }

  Future<void> toggleShuffle() async {
    _queue.toggleShuffle();
    _checkpoint();
    notifyListeners();
    _maybeTriggerAutoplay();
  }

  Future<void> cycleRepeat() async {
    if (_queue.cycleRepeat()) {
      _saveQueue();
    } else {
      _checkpoint();
    }
    notifyListeners();
    if (repeat == 0) _maybeTriggerAutoplay();
  }

  void _queueChanged() {
    _saveQueue();
    notifyListeners();
  }

  Future<void> playNext(MusicTrack track) async {
    if (current == null) return start([track], 0);
    if (_queue.playNext(track)) _queueChanged();
  }

  Future<void> append(MusicTrack track) => appendAll([track]);

  Future<void> appendAll(List<MusicTrack> tracks) async {
    if (_disposed || tracks.isEmpty) return;
    if (current == null) {
      final ids = <String>{};
      final playable = [
        for (final track in tracks)
          if (track.isYouTube && ids.add(track.id)) track,
      ];
      return playCollection(playable);
    }
    if (_queue.appendAll(tracks)) _queueChanged();
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (_queue.reorder(oldIndex, newIndex)) _queueChanged();
  }

  Future<void> clearUpNext() async {
    if (_queue.clearUpcoming()) _queueChanged();
  }

  Future<void> remove(int at) async {
    if (_queue.remove(at)) _queueChanged();
  }

  void setAutoplay(bool enabled) {
    if (_autoplay == enabled) return;
    unawaited(_saveSetting('autoplay', _autoplay, enabled, _applyAutoplay));
    _applyAutoplay(enabled);
    notifyListeners();
  }

  void _applyAutoplay(bool enabled) {
    _autoplay = enabled;
    if (enabled) {
      _queue.clearedUpcoming = false;
      _checkpoint();
      _maybeTriggerAutoplay();
    } else {
      _waitingForRelated = false;
      if (_queue.removeAutoplay()) _saveQueue();
    }
  }

  void setPlayerStyle(MusicPlayerStyle style) {
    if (_playerStyle == style) return;
    final previous = _playerStyle;
    _playerStyle = style;
    unawaited(
      _saveSetting('playerStyle', previous, style, (v) => _playerStyle = v),
    );
    notifyListeners();
  }

  void setBackgroundStyle(MusicBackgroundStyle style) {
    if (_backgroundStyle == style) return;
    final previous = _backgroundStyle;
    _backgroundStyle = style;
    unawaited(
      _saveSetting(
        'backgroundStyle',
        previous,
        style,
        (v) => _backgroundStyle = v,
      ),
    );
    notifyListeners();
  }

  void setLyricsOffset(int offsetMs) {
    final previous = _lyricsOffsetMs;
    final next = _lyricsOffsetMs = offsetMs.clamp(-5000, 5000);
    final track = current;
    if (track != null) {
      unawaited(
        _saveSetting('offset.${track.provider}.${track.id}', previous, next, (
          v,
        ) {
          final active = current;
          if (active != null && MusicHistoryService.same(track, active))
            _lyricsOffsetMs = v;
        }),
      );
    }
    notifyListeners();
  }

  Future<void> refreshLyrics() => _loadLyrics(forceRefresh: true);

  Future<void> _loadLyrics({required bool forceRefresh}) async {
    final track = current;
    if (track == null) return;
    final context = _contextId;
    final request = ++_lyricsRequest;
    bool valid() =>
        !_disposed && context == _contextId && request == _lyricsRequest;
    lyricsLoadingNotifier.value = true;
    try {
      final data = await repository
          .fetchLyrics(track, forceRefresh: forceRefresh)
          .timeout(_loadLimit);
      if (valid()) lyricsNotifier.value = data;
    } on Exception {
      // Keep existing lyrics on refresh failure; the empty state offers retry.
    } finally {
      if (valid()) lyricsLoadingNotifier.value = false;
    }
  }

  Future<void> _setVolume(double gain) =>
      _videoCommand((video) => video.setVolume(gain));

  void setSleepTimer(Duration total) {
    cancelSleepTimer();
    if (total <= Duration.zero) return;
    _sleepTotalDuration = total;
    _sleepEndsAt = DateTime.now().add(total);
    sleepTimer.value = SleepTimerState(active: true, remaining: total);
    _sleepTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      _tickSleepTimer();
    });
    notifyListeners();
  }

  void extendSleepTimer() {
    if (!sleepTimer.value.active || sleepTimer.value.endOfTrack) return;
    setSleepTimer(sleepTimer.value.remaining + const Duration(minutes: 5));
  }

  void setSleepTimerEndOfTrack() {
    cancelSleepTimer();
    sleepTimer.value = const SleepTimerState(active: true, endOfTrack: true);
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepEndsAt = null;
    _sleepTotalDuration = Duration.zero;
    if (sleepTimer.value.active) {
      if (sleepTimer.value.windDownFactor > 0) unawaited(_setVolume(1.0));
      final wasEndOfTrack = sleepTimer.value.endOfTrack;
      sleepTimer.value = SleepTimerState.idle;
      if (wasEndOfTrack) _maybeTriggerAutoplay();
      notifyListeners();
    }
  }

  void _tickSleepTimer() {
    final endsAt = _sleepEndsAt;
    if (endsAt == null) return;
    final remaining = endsAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      unawaited(pause());
      cancelSleepTimer();
      return;
    }
    // Wind-down window: last 30s (or 1/3 of short timers)
    final windDownSec = min(30, max(5, _sleepTotalDuration.inSeconds ~/ 3));
    double factor = 0.0;
    if (preferences.windDown && remaining.inSeconds <= windDownSec) {
      factor = (1.0 - (remaining.inSeconds / windDownSec)).clamp(0.0, 1.0);
      _applyFade(factor);
    }
    sleepTimer.value = SleepTimerState(
      active: true,
      remaining: remaining,
      windDownFactor: factor,
    );
  }

  void _applyFade(double factor) {
    final gain = pow(cos(factor * (pi / 2)), 2).toDouble().clamp(0.05, 1.0);
    unawaited(_setVolume(gain));
  }

  void _checkEndOfTrackWindDown() {
    if (!preferences.windDown || !sleepTimer.value.endOfTrack) return;
    if (duration <= 0) return;
    final leftMs = duration - position.value;
    if (leftMs > 12000 && sleepTimer.value.windDownFactor > 0) {
      unawaited(_setVolume(1.0));
      sleepTimer.value = const SleepTimerState(active: true, endOfTrack: true);
    } else if (leftMs <= 12000 && leftMs > 0) {
      final factor = (1.0 - (leftMs / 12000.0)).clamp(0.0, 1.0);
      _applyFade(factor);
      sleepTimer.value = SleepTimerState(
        active: true,
        endOfTrack: true,
        remaining: Duration(milliseconds: leftMs),
        windDownFactor: factor,
      );
    }
  }

  bool liked(MusicTrack track) => _listening.liked(track);

  void favorite(MusicTrack track) {
    _listening.favorite(track);
    if (_listening.liked(track)) _badges.favorite(track);
    notifyListeners();
  }

  Future<bool> clearHistory() => _clearingHistory ??= _clearHistory()
      .whenComplete(() => _clearingHistory = null);

  Future<bool> _clearHistory() async {
    try {
      await _listening.clear();
    } on HiveError {
      _storageError();
      return false;
    } on IOException {
      _storageError();
      return false;
    }
    if (!_disposed) {
      taste.clearHistory();
      repository.clearCache();
      notifyListeners();
    }
    return true;
  }

  void replaceUnavailable(MusicTrack old, MusicTrack replacement) {
    if (old.isYouTube || !replacement.isYouTube) return;
    _listening.replaceUnavailable(old, replacement);
    var changed = false;
    for (final playlist in playlists.values) {
      for (var i = 0; i < playlist.length; i++) {
        if (MusicHistoryService.same(playlist[i], old)) {
          playlist[i] = replacement.withAddedAt(playlist[i].addedAt);
          changed = true;
        }
      }
    }
    if (changed) _savePlaylists();
    notifyListeners();
  }

  /// Metadata refresh never substitutes the actively playing object. The
  /// library's independent occurrences retain their individual date added.
  void refreshLibraryMetadata(Map<String, MusicTrack> replacements) {
    if (_disposed || replacements.isEmpty) return;
    bool refresh(List<MusicTrack> items) {
      var changed = false;
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        if (!item.isYouTube) continue;
        final fresh = replacements[item.id];
        if (fresh == null || !fresh.isYouTube || fresh.id != item.id) continue;
        items[i] = fresh.withAddedAt(item.addedAt);
        changed = true;
      }
      return changed;
    }

    final changed = _listening.refreshMetadata(refresh);
    var updatedPlaylists = false;
    for (final playlist in playlists.values) {
      if (refresh(playlist)) updatedPlaylists = true;
    }
    if (updatedPlaylists) _savePlaylists();
    if (changed || updatedPlaylists) notifyListeners();
  }

  void createPlaylist(String name, [List<MusicTrack> initial = const []]) {
    final key = name.trim();
    if (key.isEmpty || playlists.containsKey(key)) return;
    playlists[key] = [for (final track in initial) track.addedNow()];
    _badges.playlist(key, playlists[key]!);
    _savePlaylists();
    notifyListeners();
  }

  void renamePlaylist(String oldName, String newName) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty ||
        playlists.containsKey(trimmed) ||
        !playlists.containsKey(oldName))
      return;
    playlists[trimmed] = playlists.remove(oldName)!;
    playlistDetails.rename(oldName, trimmed);
    _badges.rename(oldName, trimmed);
    _savePlaylists();
    notifyListeners();
  }

  void deletePlaylist(String name) {
    if (playlists.remove(name) != null) {
      playlistDetails.delete(name);
      _savePlaylists();
      notifyListeners();
    }
  }

  void addPlaylistTracks(String name, List<MusicTrack> tracks) {
    final key = name.trim();
    if (key.isEmpty || tracks.isEmpty) return;
    final items = playlists[key] ??= [];
    final seen = {for (final track in items) (track.provider, track.id)};
    final count = items.length;
    for (final track in tracks) {
      if (seen.add((track.provider, track.id))) items.add(track.addedNow());
    }
    if (count == items.length) return;
    _badges.playlist(key, items);
    _savePlaylists();
    notifyListeners();
  }

  void editPlaylist(String name, MusicTrack track, {bool remove = false}) {
    if (!remove) return addPlaylistTracks(name, [track]);
    final list = playlists[name.trim()];
    if (list == null) return;
    final count = list.length;
    list.removeWhere((t) => MusicHistoryService.same(t, track));
    if (list.length == count) return;
    _savePlaylists();
    notifyListeners();
  }

  void reorderPlaylist(String name, int from, int to) {
    final tracks = playlists[name];
    if (tracks == null ||
        from == to ||
        from < 0 ||
        to < 0 ||
        from >= tracks.length ||
        to >= tracks.length)
      return;
    tracks.insert(to, tracks.removeAt(from));
    _savePlaylists();
    notifyListeners();
  }

  void removePlaylistTrack(String name, int index) {
    final tracks = playlists[name];
    if (tracks == null || index < 0 || index >= tracks.length) return;
    tracks.removeAt(index);
    _savePlaylists();
    notifyListeners();
  }

  void _savePlaylists() {
    _playlistsRevision++;
    _save(
      'playlists',
      playlists.map(
        (key, tracks) => MapEntry(key, MusicLibraryStore.encodeTracks(tracks)),
      ),
    );
  }

  @override
  void dispose() {
    removeListener(_publishListening);
    _badges.dispose();
    if (_focus.isMusicClient(_pauseForFocus)) {
      SocialService.instance.setActivity('listening', null);
      _checkpoint();
    }
    _disposed = true;
    _intent++;
    _lifecycle?.dispose();
    preferences.dispose();
    taste.dispose();
    playlistDetails.dispose();
    _watchdog?.cancel();
    _sleepTicker?.cancel();
    final closing = _closeVideo();
    _releaseFocus();
    _focus.unregisterMusicPauser(_pauseForFocus, closing: closing);
    unawaited(_subscription?.cancel());
    _playback?.dispose();
    repository.dispose();
    position.dispose();
    sleepTimer.dispose();
    lyricsNotifier.dispose();
    lyricsLoadingNotifier.dispose();
    relatedNotifier.dispose();
    relatedLoadingNotifier.dispose();
    super.dispose();
  }
}

final class _PendingSetting {
  _PendingSetting(this.confirmed);
  Object confirmed;
  int revision = 0;
  int confirmedRevision = 0;
}
