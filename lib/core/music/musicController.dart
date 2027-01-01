import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/music/providers/playback_provider.dart';
import 'package:kumaanime/core/music/repositories/audio_library.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/music/services/music_badge_tracker.dart';
import 'package:kumaanime/core/music/services/music_history_service.dart';
import 'package:kumaanime/core/music/services/music_session_focus.dart';
import 'package:kumaanime/core/music/services/playback_recovery.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/features/music/controllers/music_preferences.dart';
import 'package:kumaanime/features/music/controllers/music_queue_controller.dart';
import 'package:kumaanime/features/music/services/music_taste.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';
import 'package:kumaanime/features/music/services/playlist_details.dart';

enum _PlaybackState { paused, loading, playing, failed, ended }

/// The only playback state observed by the dock, full player, queue and library.
/// Playback is owned by a selection, not a visible route. Each intent invalidates
/// stale decoder, connection and audio-focus callbacks.
class MusicController extends ChangeNotifier {
  MusicController({
    MusicPlayback? playback,
    MusicSessionFocus? sessionFocus,
    Box? storage,
    MusicRepository? repository,
  }) : _sessionFocus = sessionFocus,
       _storage = storage ?? Hive.box(HiveBox.kumaanime.boxName),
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
    _sources = _playback == null ? null : PlaybackProvider(_playback);
    _audio = AudioLibrary(_library, _sources, _references, notifyListeners);
    taste = MusicTaste(_storage)..addListener(_tasteChanged);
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
      ..registerMusicResume(_captureResume);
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
  final MusicSessionFocus? _sessionFocus;
  final _recovery = PlaybackRecovery();
  late final PlaybackProvider? _sources;
  late final AudioLibrary _audio;
  Future<void> Function()? _resumeAfterSystem;
  int? _heldSession;
  bool _systemInterrupted = false;
  String? _playbackError;
  String? get playbackError => _playbackError;

  Iterable<MusicTrack> _references() sync* {
    yield* queue;
    yield* favorites;
    yield* history;
    yield* playlists.values.expand((tracks) => tracks);
  }

  List<MusicTrack> get audioLibrary => _audio.items;
  Future<List<MusicTrack>> pickAudio() => _audio.pick();
  Future<MusicTrack> addAudioStream(String url, String title) =>
      _audio.addStream(url, title);
  Future<void> forgetAudio(MusicTrack track) => _audio.forget(track);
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
  List<double> _availableSpeeds = const [];
  double _playbackSpeed = 1;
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
  int _request = DateTime.now().microsecondsSinceEpoch;
  bool _showPlayer = false;
  int _heard = 0;
  bool _qualified = false;
  List<double>? _sample;
  final _radioHistory = <String, List<MusicTrack>>{};
  List<MusicTrack> _radioBatch = const [];
  bool _radio = false;
  bool _canAttach = false;
  bool _ready = false;
  bool _awaitingPause = false;
  bool _interrupted = false;
  MusicTransport? _transport;
  Future<void>? _closing;
  Future<void>? _pausing;
  bool _confirmed = false;
  bool _canPlay = false;
  (int, int, int)? _resumeSample;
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
      playing && track != null && track.isYouTube && !track.madeForKids
          ? track.title
          : null,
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
    if (_foreground == foreground && state != AppLifecycleState.detached)
      return;
    _foreground = foreground;
    if (foreground) {
      _configureCache();
    } else if (_playback?.supportsBackgroundPlayback != true) {
      closeTransport(_request);
    } else {
      _checkpoint();
    }
  }

  void _preferencesChanged() {
    if (!preferences.listenHistory) _forgetSession();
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
    if (_ready) _applySpeed();
  }

  void _forgetSession() {
    _sample = null;
    _radioHistory.clear();
  }

  void _tasteChanged() {
    if (!taste.useLibrary) _forgetSession();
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
    _radioHistory.clear();
    notifyListeners();
  }

  List<double> get speeds => _availableSpeeds;
  double get speed => _playbackSpeed;

  void setSpeed(double rate) {
    if (!speeds.contains(rate)) return;
    preferences.speed = rate;
  }

  void transportRates(MusicTransport player, List<double> rates) {
    if (!identical(player, _transport) || _disposed) return;
    final available = rates.where((v) => v >= .25 && v <= 2).toSet().toList()
      ..sort();
    if (listEquals(_availableSpeeds, available)) return;
    _availableSpeeds = List.unmodifiable(available);
    if (_ready) _applySpeed();
    notifyListeners();
  }

  void transportRateChanged(MusicTransport player, double rate) {
    if (!identical(player, _transport) ||
        !_ready ||
        !_availableSpeeds.contains(rate))
      return;
    _playbackSpeed = rate;
    preferences.speed = rate;
    notifyListeners();
  }

  void _applySpeed() {
    final rate = preferences.speed;
    if (!_availableSpeeds.contains(rate) || _playbackSpeed == rate) return;
    final player = _transport;
    if (player is MusicRatePlayback) {
      unawaited(_send((_) => (player as MusicRatePlayback).setRate(rate)));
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
    _audio.referencesChanged();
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

  int get playbackRequest => _request;
  bool get canAttachTransport => _canAttach;
  bool get needsPlayerPresentation => _showPlayer;
  bool get hasPlaybackSession => _ready && _transport != null;
  bool get playbackCompleted => _ended;
  bool get canSeek =>
      !failed &&
      !loading &&
      duration > 0 &&
      switch (_transport) {
        ChannelMusicTransport player => player.seekable,
        _ => true,
      };
  void playerPresented() => _showPlayer = false;

  void _transition(_PlaybackState state) {
    _watchdog?.cancel();
    if (state != _PlaybackState.playing) _badges.interrupt();
    _state = state;
    if (loading) {
      _watchdog = Timer(_loadLimit, _stalled);
    } else if (playing) {
      var last = position.value;
      _watchdog = Timer.periodic(_loadLimit, (_) {
        if (last == position.value) {
          _stalled();
        } else {
          last = position.value;
        }
      });
    }
  }

  bool get _active =>
      !_disposed &&
      (_foreground || _playback?.supportsBackgroundPlayback == true) &&
      _focus.isMusicClient(_pauseForFocus);
  bool get _ownsFocus => _active && _focus.activeOwner == MediaAudioOwner.music;
  bool _valid(int intent) => _active && _intent == intent && _wantsPlay;

  void _stalled() => _failure(
    current?.audioUri?.scheme == 'https' ? 'network' : 'unavailable',
  );

  void _failure([String reason = 'unavailable']) {
    if (_disposed || current == null || failed) return;
    final stream = current!.audioUri?.scheme == 'https';
    if (stream && !_offline && _ownsFocus && _wantsPlay) {
      final selection = _contextId;
      if (_recovery.schedule(reason, position.value, () {
        if (_disposed || !_wantsPlay || !_ownsFocus || selection != _contextId)
          return;
        if (_offline) {
          _failure('network');
        } else {
          unawaited(_begin(expand: false, userInitiated: false));
        }
      })) {
        _intent++;
        _checkpoint();
        unawaited(_close());
        _transition(_PlaybackState.loading);
        notifyListeners();
        return;
      }
    }
    _playbackError = reason;
    _recovery.reset();
    _recoverOnReconnect =
        _offline &&
        _wantsPlay &&
        _ownsFocus &&
        (stream
            ? reason == 'network'
            : current!.isYouTube && _transport != null);
    _intent++;
    _waitingForRelated = false;
    _transition(_PlaybackState.failed);
    _checkpoint();
    unawaited(_close());
    _releaseFocus();
    notifyListeners();
  }

  void _platformError(Object error) {
    if (!_disposed && _nativeFocus != null) _failure();
  }

  Future<void> _acquireNative(int intent) async {
    final bridge = _playback;
    if (bridge == null) return;
    final request = _nativeFocus = _request;
    final native = current?.isNative == true;
    try {
      await bridge
          .send('acquireFocus', {
            'request': request,
            'native': native,
            'pauseOnDisconnect': _pauseOnDisconnect,
          })
          .timeout(_loadLimit);
      final session = _sessionFocus;
      if (!native || session == null || !_valid(intent) || !_ownsFocus) return;
      _heldSession = request;
      final granted = await session.acquire(request).timeout(_loadLimit);
      if (!granted && _valid(intent)) _failure();
    } on Exception {
      if (_valid(intent)) _failure();
    }
  }

  void _abandonSession() {
    final session = _heldSession;
    if (session == null) return;
    _heldSession = null;
    unawaited(_sessionFocus!.release(session));
  }

  void _releaseFocus() {
    if (!_systemInterrupted) _abandonSession();
    if (_transport is NativeAudioTransport) _unbindEffects();
    _resumeSample = null;
    _canPlay = _confirmed = false;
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
          unawaited(_begin(expand: false, userInitiated: false));
        }
      }
    }
    final remote = _transport;
    if (remote is ChannelMusicTransport &&
        event['request'] == remote.request &&
        event['musicState'] is String) {
      _remoteUpdate(remote, event);
      return;
    }
    if (_nativeFocus == null || event['request'] != _nativeFocus) return;
    final command = event['youtubeCommand'];
    if (command == 'interruptionBegan' ||
        (command == 'disconnected' && _pauseOnDisconnect)) {
      unawaited(_pause(interrupted: true));
    }
  }

  void _remoteUpdate(ChannelMusicTransport player, Map event) {
    final state = switch (event['musicState']) {
      'ended' => 0,
      'playing' => 1,
      'paused' => 2,
      'buffering' => 3,
      'unavailable' => -1,
      _ => null,
    };
    if (state == null) return;
    if (state == -1) {
      final error = event['error'];
      final offset = event['position'];
      if (player is NativeAudioTransport &&
          _confirmed &&
          offset is int &&
          offset > position.value) {
        position.value = duration > 0 ? offset.clamp(0, duration) : offset;
      }
      _failure(error is String ? error : 'unavailable');
      return;
    }
    if (player is NativeAudioTransport && _wantsPlay && _ownsFocus) {
      if (event['sessionId'] case final int id when id > 0) {
        if (state == 1 || state == 3) _bindEffects(id);
      }
      if (event['rate'] case final num rate
          when rate != _playbackSpeed && rate == preferences.speed) {
        transportRateChanged(player, rate.toDouble());
      }
    }
    final wasSeekable = player.seekable;
    player.seekable = event['seekable'] == true;
    final offset = event['position'] as int? ?? -1;
    final total = event['duration'] as int? ?? -1;
    final resume =
        player is YouTubeMusicTransport && state == 1 && _canPlay && _ownsFocus
        ? player.takeResumePosition()
        : null;
    final restoring = resume != null && (total <= 0 || resume < total);
    if (restoring) unawaited(_send((remote) => remote.seek(resume)));
    transportUpdate(
      player,
      state,
      restoring || offset < 0 ? position.value : offset,
      total,
    );
    if (wasSeekable != player.seekable && identical(_transport, player)) {
      notifyListeners();
    }
  }

  Future<void> _send(Future<void> Function(MusicTransport) send) async {
    final player = _transport;
    if (player == null || !_ready) return;
    final intent = _intent;
    try {
      await send(player).timeout(_loadLimit);
    } on Exception {
      if (identical(player, _transport) && _intent == intent) {
        transportUnavailable(_request);
      }
    }
  }

  int? _audioSessionId;

  void _bindEffects(int id) {
    if (_audioSessionId == id || !Platform.isAndroid) return;
    _audioSessionId = id;
    unawaited(AudioFxService.instance.attachMusic(this, id));
  }

  void _unbindEffects() {
    if (_audioSessionId == null) return;
    _audioSessionId = null;
    AudioFxService.instance.detachMusic(this);
  }

  Future<void>? _close() {
    _unbindEffects();
    _canAttach = _ready = _confirmed = false;
    _availableSpeeds = const [];
    _playbackSpeed = 1;
    final player = _transport;
    if (player == null) return _closing;
    _transport = null;
    return _closing = _detach(player).whenComplete(() => _closing = null);
  }

  Future<void> _detach(MusicTransport player) async {
    try {
      await player.close();
    } on Exception catch (error) {
      debugPrint('Music session closed: ${error.runtimeType}');
    }
  }

  bool attachTransport(int request, MusicTransport player) {
    if (!_ownsFocus ||
        !_canAttach ||
        !_wantsPlay ||
        request != _request ||
        _transport != null)
      return false;
    _transport = player;
    _transition(_PlaybackState.loading);
    return true;
  }

  void transportUnavailable(int request) {
    if (request != _request || !_canAttach || _disposed) return;
    _failure();
  }

  /// A retired request cannot reconnect or append delayed radio results.
  void closeTransport(int request) {
    if (_disposed || request != _request || current == null) return;
    _cancelRecovery();
    _intent++;
    _showPlayer = false;
    _recoverOnReconnect = _waitingForRelated = false;
    if (_wantsPlay) _transition(_PlaybackState.paused);
    if (_focus.isMusicClient(_pauseForFocus)) _checkpoint();
    unawaited(_close());
    _releaseFocus();
    notifyListeners();
  }

  void transportReady(MusicTransport player) {
    if (!identical(player, _transport) || !_active || _ready) return;
    _ready = true;
    if (!_wantsPlay || !_ownsFocus || !_canPlay) return;
    _applySpeed();
    if (sleepTimer.value.windDownFactor > 0) {
      _applyFade(sleepTimer.value.windDownFactor);
    }
    _transition(_PlaybackState.loading);
    if (position.value > 0) {
      final target = position.value;
      unawaited(_send((video) => video.seek(target)));
    }
    unawaited(_send((video) => video.play()));
  }

  void transportUpdate(
    MusicTransport player,
    int state,
    int offset,
    int total,
  ) {
    if (!identical(player, _transport) || !_ready || _disposed || failed)
      return;
    if (!_active ||
        _focus.musicBlocked ||
        _interrupted ||
        _ended ||
        _awaitingPause) {
      if (state == 1) unawaited(_send((video) => video.pause()));
      if (state == 2) _awaitingPause = false;
      return;
    }
    if (!_wantsPlay) {
      if (state == 1) {
        // Only a confirmed pause permits a new provider-initiated resume.
        unawaited(_resumeFromTransport(player, offset, total));
      } else if (state == 2 && duration > 0) {
        position.value = offset.clamp(0, duration);
      }
      return;
    }
    if (_resumeSample != null) {
      // Keep only the latest active sample while audio focus is pending.
      if (state == 1 || state == 3) _resumeSample = (state, offset, total);
      if (state == 0 || state == 2) {
        _intent++;
        _transition(_PlaybackState.paused);
        _releaseFocus();
        notifyListeners();
      }
      return;
    }
    if (!_ownsFocus || !_canPlay) {
      if (state == 1) unawaited(_send((video) => video.pause()));
      if (state == 2 && !_canPlay) unawaited(pause());
      return;
    }
    final was = (_state, duration);
    if (total > 0) duration = total;
    if (state == 0) {
      if (!_confirmed) return;
      _countHeard(duration);
      _finish();
      return;
    }
    if (state != 1 && state != 2 && state != 3) return;
    final next = duration > 0 ? offset.clamp(0, duration) : max(0, offset);
    final progressed = next > position.value;
    if (state == 1) _recovery.progressed(next);
    if (state == 1 && current!.isYouTube && _canRecord(current!)) {
      _badges.sample(current, _contextId, next, speed);
    } else {
      _badges.interrupt();
    }
    // Never count a seek, paused interval or an unconfirmed buffer as listening.
    if (state == 1 &&
        (_confirmed || (!_started && player is! ChannelMusicTransport))) {
      _countHeard(next);
    }
    if (state != 3 || progressed) position.value = next;
    if (state == 1 && !playing) {
      _confirmed = true;
      _transition(_PlaybackState.playing);
      if (!_started) {
        _started = true;
        if (_canRecord(current!)) {
          if (current!.isYouTube && taste.useLibrary) {
            if (!_qualified && !playCounts.containsKey(current!.id)) {
              taste.started(current!);
            }
            _sample = MusicAffinity(
              taste: taste,
              history: history,
              favorites: favorites,
              playlists: playlists.values,
              playCounts: playCounts,
            ).listeningSample(current!);
          }
          _listening.record(current!);
          _audio.referencesChanged();
        }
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

  Future<void> _resumeFromTransport(
    MusicTransport player,
    int offset,
    int total,
  ) async {
    final intent = ++_intent;
    _resumeSample = (1, offset, total);
    _transition(_PlaybackState.loading);
    final claim = _claim(intent);
    notifyListeners();
    if (!await claim || !_valid(intent) || !_ownsFocus) return;
    final sample = _resumeSample!;
    _resumeSample = null;
    _canPlay = true;
    transportUpdate(player, sample.$1, sample.$2, sample.$3);
  }

  void _countHeard(int offset) {
    final delta = offset - position.value;
    if (delta <= 0 || !current!.isYouTube || !_canRecord(current!)) return;
    _heard += delta;
    if (!_qualified && _heard >= 10000) {
      _qualified = true;
      taste.listened(current!);
    }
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
    if (current!.isNative) {
      lyricsLoadingNotifier.value = relatedLoadingNotifier.value = false;
      return;
    }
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
      _radioBatch = tracks;
      relatedNotifier.value = _recommendations(tracks, [track]);
      if (_queue.clearedUpcoming || !_active) return;
      if (_waitingForRelated &&
          _ended &&
          _transport != null &&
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
      current?.isYouTube == true &&
      _autoplay &&
      !_queue.clearedUpcoming &&
      repeat == 0 &&
      !sleepTimer.value.endOfTrack &&
      (!hasUpcoming || (!shuffle && queue.length - index - 1 <= 3));

  void _maybeTriggerAutoplay() {
    if (_mayAutoplay && playing && _ownsFocus) _extendQueue(8, automatic: true);
  }

  List<MusicTrack> _recommendations(
    List<MusicTrack> related,
    List<MusicTrack> excluded,
  ) => MusicRecommendationEngine.queueRecommendations(
    current: current!,
    queue: excluded,
    related: related,
    taste: taste,
    history: history,
    favorites: favorites,
    playCounts: playCounts,
  );

  bool _extendQueue(int limit, {required bool automatic}) {
    final seed = current!;
    final candidates = _radioBatch.isEmpty
        ? relatedNotifier.value
        : _radioBatch;
    final batches = <List<MusicTrack>>[candidates];
    if (_canRecord(seed) && taste.useLibrary && _radioHistory.isNotEmpty) {
      final active = MusicTrendingService.artistKey(seed);
      for (final artist in _radioHistory.keys.toList().reversed) {
        if (artist != active) batches.add(_radioHistory[artist]!);
        if (batches.length == 3) break;
      }
    }
    final picks = MusicRecommendationEngine.blendRadio(batches, queue);
    final tracks = _recommendations(picks, queue);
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

  Future<void> _select({
    bool replaced = false,
    bool radio = false,
    bool userInitiated = true,
  }) async {
    _cancelRecovery();
    _contextId++;
    _sample = null;
    if (replaced) _radioHistory.clear();
    _radioBatch = const [];
    _started = _qualified = false;
    _heard = 0;
    _radio = radio;
    _transition(_PlaybackState.paused);
    _releaseFocus();
    unawaited(_close());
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
    await _begin(expand: replaced, userInitiated: userInitiated);
  }

  Future<void> _begin({bool expand = true, required bool userInitiated}) async {
    if (userInitiated) _recovery.reset();
    _playbackError = null;
    final intent = ++_intent;
    _recoverOnReconnect = _waitingForRelated = false;
    _interrupted = _awaitingPause = false;
    if (!_active ||
        _systemInterrupted ||
        _focus.activeOwner == MediaAudioOwner.interrupted) {
      _transition(_PlaybackState.paused);
      _interrupted = true;
      notifyListeners();
      return;
    }
    if (_transport == null) _request++;
    _showPlayer = false;
    _transition(_PlaybackState.loading);
    final claim = _claim(intent);
    notifyListeners();
    if (!await claim || !_valid(intent) || !_ownsFocus) return;
    _canPlay = true;
    if (_transport == null) {
      _showPlayer = expand && _foreground;
      _canAttach = true;
      notifyListeners();
      unawaited(_openTransport(_request, current!));
    } else if (_ready) {
      await _send((video) => video.play());
    }
  }

  Future<void> _openTransport(int request, MusicTrack track) async {
    try {
      final pending = _sources?.connect(request, track);
      if (pending == null) {
        transportUnavailable(request);
        return;
      }
      var expired = false;
      final player = await pending
          .then((player) async {
            if (expired && player != null) {
              await _detach(player);
              return null;
            }
            return player;
          })
          .timeout(
            _loadLimit,
            onTimeout: () {
              expired = true;
              throw TimeoutException('Music provider connection timed out');
            },
          );
      if (player == null) {
        if (_transport == null) transportUnavailable(request);
      } else if (attachTransport(request, player)) {
        if (player is NativeAudioTransport)
          transportRates(player, NativeAudioTransport.rates);
        transportReady(player);
      } else {
        await _detach(player);
      }
    } on Exception {
      if (_transport == null) transportUnavailable(request);
    }
  }

  Future<bool> _claim(int intent) async {
    try {
      await _focus.claimForMusic().timeout(_loadLimit);
      await _pausing;
      await _closing?.timeout(_loadLimit);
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
    _cancelRecovery();
    _intent++;
    _contextId++;
    _recoverOnReconnect = _waitingForRelated = _needsMetadata = false;
    _showPlayer = false;
    _forgetSession();
    _radioBatch = const [];
    _transition(_PlaybackState.paused);
    final closing = _close();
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

  Future<void> Function()? _captureResume() {
    if (_systemInterrupted) return _resumeAfterSystem;
    if (!playing || !_confirmed || !_active) return null;
    final selection = _contextId;
    final player = _transport;
    return () async {
      if (!_active ||
          !_interrupted ||
          _contextId != selection ||
          _transport != player ||
          failed ||
          _ended ||
          _wantsPlay)
        return;
      if (!_systemInterrupted && !_focus.musicBlocked) {
        await _begin(expand: false, userInitiated: false);
      }
    };
  }

  void _cancelRecovery() {
    if (_focus.isMusicClient(_pauseForFocus)) _focus.cancelMusicResume();
    _resumeAfterSystem = null;
    _systemInterrupted = false;
    _recovery.reset();
    _abandonSession();
  }

  Future<void> pause() {
    _cancelRecovery();
    return _pause(interrupted: false);
  }

  Future<void> interrupt() {
    _cancelRecovery();
    return _pause(interrupted: true);
  }

  /// A transient system loss must keep the OS request alive for the gain event.
  /// Permanent loss and noisy routes require explicit user playback instead.
  Future<void> systemInterruption({
    required bool begin,
    required bool transient,
  }) async {
    if (_disposed) return;
    if (!transient) {
      if (begin) await interrupt();
      return;
    }
    if (begin) {
      if (_systemInterrupted || !_wantsPlay) return;
      _resumeAfterSystem = _captureResume();
      _systemInterrupted = _resumeAfterSystem != null;
      await _pause(interrupted: true);
    } else if (_systemInterrupted) {
      _systemInterrupted = false;
      final resume = _resumeAfterSystem;
      _resumeAfterSystem = null;
      if (!_focus.musicBlocked) await resume?.call();
      if (!_ownsFocus) _abandonSession();
    }
  }

  Future<void> _retire() async {
    closeTransport(_request);
    await _closing;
  }

  Future<void> _pauseForFocus() async {
    final owned = _wantsPlay && _ready;
    await _pause(interrupted: true);
    await _closing;
    if (owned && failed) throw StateError('Music pause was not confirmed');
  }

  Future<void> _pause({required bool interrupted}) async {
    if (_disposed) return;
    _recovery.reset();
    _intent++;
    _showPlayer = false;
    _recoverOnReconnect = _waitingForRelated = false;
    if (interrupted) _interrupted = true;
    if (!_wantsPlay) {
      await _pausing;
      return;
    }
    _awaitingPause = true;
    _transition(_PlaybackState.paused);
    if (!_ready) unawaited(_close());
    _checkpoint();
    final pausing = _pausing = _pauseTransport();
    _releaseFocus();
    notifyListeners();
    await pausing;
    if (identical(_pausing, pausing)) _pausing = null;
  }

  Future<void> _pauseTransport() async {
    final player = _transport;
    if (player == null || !_ready) return;
    try {
      await player.pause().timeout(const Duration(seconds: 3));
    } on Exception {
      if (identical(player, _transport)) _failure();
    }
  }

  Future<void> toggle() async {
    if (_disposed || current == null) return;
    if (_wantsPlay) return pause();
    if (_systemInterrupted) return;
    if (_ended) return _select();
    if (_needsMetadata) _loadMetadata();
    await _begin(userInitiated: true);
  }

  void _rememberRadio(MusicTrack track) {
    if (!_qualified ||
        !_canRecord(track) ||
        !taste.useLibrary ||
        _radioBatch.isEmpty)
      return;
    final artist = MusicTrendingService.artistKey(track);
    _radioHistory.remove(artist);
    _radioHistory[artist] = _radioBatch;
    if (_radioHistory.length > 12)
      _radioHistory.remove(_radioHistory.keys.first);
  }

  void _finish() {
    if (_started && current!.isYouTube && _canRecord(current!)) {
      _rememberRadio(current!);
      taste.complete(current!, sample: _sample);
    }
    _transition(_PlaybackState.ended);
    _confirmed = false;
    position.value = duration;
    _checkpoint();
    _releaseFocus();
    if (sleepTimer.value.endOfTrack) {
      cancelSleepTimer();
      return;
    }
    if (repeat == 1) {
      unawaited(_select(userInitiated: false));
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
        _transport == null ||
        _interrupted ||
        _focus.activeOwner != MediaAudioOwner.none)
      return;
    _queue.next();
    unawaited(_select(userInitiated: false));
  }

  void _recordSkip(MusicTrack previous) {
    if (_started &&
        !_ended &&
        previous.isYouTube &&
        _canRecord(previous) &&
        !identical(previous, current)) {
      if (duration > 0 && _heard >= duration * .8) {
        taste.complete(previous, sample: _sample);
      } else if (_heard < 30000) {
        taste.skip(previous, sample: _sample);
        return;
      }
      _rememberRadio(previous);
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
    if (canSeek && !_ended && position.value > 3500) return seek(0);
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
    if (_transport is ChannelMusicTransport && !canSeek) return;
    final target = ms.clamp(0, duration);
    if (_ended) {
      _transition(_PlaybackState.paused);
      _waitingForRelated = false;
      _interrupted = true;
      if (_transport is ChannelMusicTransport) unawaited(_close());
      notifyListeners();
    }
    _badges.interrupt();
    position.value = target;
    _checkpoint();
    if (_ready) await _send((video) => video.seek(target));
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
    if (current == null) return appendAll([track]);
    if (_queue.playNext(track)) _queueChanged();
  }

  Future<void> append(MusicTrack track) => appendAll([track]);

  Future<void> appendAll(List<MusicTrack> tracks) async {
    if (_disposed || tracks.isEmpty) return;
    if (current == null) {
      final ids = <String>{};
      final playable = [
        for (final track in tracks)
          if (track.playable && ids.add(track.id)) track,
      ];
      if (_queue.replace(playable)) {
        await _select(replaced: true, userInitiated: false);
      }
      return;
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

  Future<void> _setVolume(double gain) async {
    final player = _transport;
    if (player is MusicGainPlayback) {
      await _send((_) => (player as MusicGainPlayback).setVolume(gain));
    }
  }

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
    _audio.referencesChanged();
    if (_listening.liked(track)) _badges.favorite(track);
    notifyListeners();
  }

  Future<bool> clearHistory() => _clearingHistory ??= _clearHistory()
      .whenComplete(() => _clearingHistory = null);

  Future<bool> _clearHistory() async {
    try {
      await _listening.clear();
      _audio.referencesChanged();
    } on HiveError {
      _storageError();
      return false;
    } on IOException {
      _storageError();
      return false;
    }
    if (!_disposed) {
      _forgetSession();
      taste.clearHistory();
      repository.clearCache();
      notifyListeners();
    }
    return true;
  }

  void replaceUnavailable(MusicTrack old, MusicTrack replacement) {
    if (old.playable || !replacement.playable) return;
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
    _audio.referencesChanged();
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
    _cancelRecovery();
    _audio.dispose();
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
    final closing = _close();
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
