import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/features/music/controllers/music_preferences.dart';

class MusicController extends ChangeNotifier {
  MusicController({
    MusicPlayback? playback,
    Box? storage,
    MusicCatalog? catalog,
    MusicRepository? repository,
  }) : _storage = storage ?? Hive.box(HiveBox.kumaanime.boxName),
       catalog = catalog ?? MusicCatalog(),
       _playback =
           playback ??
           (Platform.isAndroid
               ? AndroidMusicPlayback()
               : DesktopMusicPlayback()) {
    this.repository =
        repository ?? MusicRepository(audiusCatalog: this.catalog);
    _library = MusicLibraryStore(_storage);
    preferences = MusicPreferences(_storage, _save);
    _lastOptions = _audioSettings;
    _lastNetwork = _networkSettings;
    _resumeEnabled = preferences.resumeSession;
    preferences.addListener(_preferencesChanged);
    addListener(_publishListening);
    _configureCache();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      _remote = IOSMusicRemote(_remoteCommand);
      addListener(_syncRemote);
    }
    if (_playback is AndroidMusicPlayback || Platform.isIOS) {
      _lifecycle = AppLifecycleListener(
        onResume: () {
          _backgrounded = false;
          _configureCache();
        },
        onHide: _onBackground,
      );
    }
    _favorites = _library.readTracks('favorites');
    _history = _library.readTracks('history');
    _playlists = _library.readPlaylists();
    _playCounts = _library.readPlayCounts();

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

    _queue = _resumeEnabled ? _library.readTracks('queue') : [];
    if (_queue.isNotEmpty) _restoreSession();
    position.addListener(_trackProgress);
    if (_playback is AndroidMusicPlayback) addListener(_syncYouTube);

    MediaAudioCoordinator.instance
      ..registerMusicPauser(_pauseForFocus)
      ..registerMusicResume(_captureResume);
    _subscription = _playback.events.listen(
      _update,
      onError: (Object error) {
        if (current?.isAudius == true && _nativeSent) _failure();
      },
    );
  }

  final Box _storage;
  late final MusicLibraryStore _library;
  final MusicCatalog catalog;
  late final MusicRepository repository;
  late final MusicPreferences preferences;
  AppLifecycleListener? _lifecycle;
  bool _backgrounded = false;
  IOSMusicRemote? _remote;
  Future<void> Function()? _interrupted;
  bool _canReconnect = true;
  bool _audioIntent = false;
  bool _lastInOrder = false;
  bool _offline = false;
  bool _recoverOnReconnect = false;
  bool _refreshedStream = false;
  bool _waitingForRelated = false;
  int _seekRevision = 0;
  late (double, bool, bool, bool, bool, bool, int) _lastOptions;
  late (int, bool, bool, bool) _lastNetwork;
  late bool _resumeEnabled;
  bool? _metered;
  bool? _wifi;
  bool _clearedUpcoming = false;
  int _lastCheckpoint = 0;
  List<double> _videoSpeeds = const [];
  double _videoSpeed = 1;
  final MusicPlayback _playback;
  late final StreamSubscription<Map> _subscription;

  late final List<MusicTrack> _favorites;
  late final List<MusicTrack> _history;
  late final Map<String, int> _playCounts;
  late final Map<String, List<MusicTrack>> _playlists;
  List<MusicTrack> get favorites => _favorites;
  List<MusicTrack> get history => _history;
  Map<String, int> get playCounts => _playCounts;
  Map<String, List<MusicTrack>> get playlists => _playlists;
  int _playlistsRevision = 0;
  int get playlistsRevision => _playlistsRevision;
  int _tasteRevision = 0;
  int get tasteRevision => _tasteRevision;
  late final List<MusicTrack> _queue;
  final _autoQueued = <MusicTrack>{};
  bool _nativeCanSkip = false;
  int _queueRevision = 0;
  int get queueRevision => _queueRevision;
  List<MusicTrack> get queue => _queue;

  final position = ValueNotifier<int>(0);
  final sleepTimer = ValueNotifier<SleepTimerState>(SleepTimerState.idle);
  final lyricsNotifier = ValueNotifier<LyricsData?>(null);
  final lyricsLoadingNotifier = ValueNotifier<bool>(false);
  final relatedNotifier = ValueNotifier<List<MusicTrack>>(const []);
  final relatedLoadingNotifier = ValueNotifier<bool>(false);

  int duration = 0, index = -1, repeat = 0;
  bool playing = false, loading = false, shuffle = false, failed = false;
  bool storageFailed = false;
  bool _autoplay = true;
  int _request = DateTime.now().microsecondsSinceEpoch;
  int _contextId = 0;
  int _recordedContext = -1;
  int _lyricsRequest = 0;
  int _videoRequest = 0;
  int _presentedRequest = 0;
  bool _isolated = false;
  bool _ended = false;
  bool _radio = false;
  bool _pausedDuringStart = false;
  bool _awaitingNative = false;
  bool _nativeSent = false;
  bool _videoCanAttach = false;
  bool _videoReady = false;
  int? _pendingVideoSeek;
  bool _videoWantsPlay = false;
  bool _videoExternal = false;
  YouTubePlayback? _video;
  Future<void>? _closingVideo;
  Timer? _watchdog;
  Timer? _progressWatchdog;
  int _lastProgress = 0;
  static const _loadLimit = Duration(seconds: 20);
  final _remaining = <MusicTrack>[];
  final _played = <MusicTrack>[];
  int _lyricsOffsetMs = 0;
  MusicPlayerStyle _playerStyle = MusicPlayerStyle.classic;
  MusicBackgroundStyle _backgroundStyle = MusicBackgroundStyle.blur;

  Timer? _sleepTicker;
  DateTime? _sleepEndsAt;
  Duration _sleepTotalDuration = Duration.zero;
  bool _disposed = false;

  void _publishListening() {
    SocialService.instance.setActivity(
      'listening',
      playing ? current?.title : null,
    );
  }

  MusicTrack? get current =>
      index < 0 || index >= _queue.length ? null : _queue[index];

  bool get continuousQueue => current?.isAudius == true && !_isolated;
  bool get hasUpcoming =>
      index >= 0 &&
      (shuffle
          ? _played.length + 1 < _queue.length
          : index + 1 < _queue.length);
  Duration get sleepDuration => _sleepTotalDuration;

  (int, bool, bool, bool) get _networkSettings => (
    preferences.cacheLimit,
    preferences.dataSaver,
    preferences.meteredSaver,
    preferences.wifiSaver,
  );

  (double, bool, bool, bool, bool, bool, int) get _audioSettings => (
    preferences.speed,
    preferences.skipSilence,
    preferences.pauseOnDisconnect,
    preferences.normalize,
    preferences.preloadNext,
    preferences.resumeOnFocus,
    preferences.crossfadeSeconds,
  );

  Map<String, Object> get _audioOptions => {
    'speed': speed,
    'skipSilence': preferences.skipSilence,
    'pauseOnDisconnect': preferences.pauseOnDisconnect,
    'normalize': preferences.normalize,
    'preloadNext': preferences.preloadNext,
    'resumeOnFocus': preferences.resumeOnFocus,
    'crossfadeSeconds': continuousQueue ? preferences.crossfadeSeconds : 0,
  };

  bool get _backgroundAudioBlocked =>
      _backgrounded && !preferences.backgroundAudio;

  void _onBackground() {
    _backgrounded = true;
    if (current?.isYouTube == true && (_videoCanAttach || loading)) {
      hideVideo(_videoRequest);
    } else if (_backgroundAudioBlocked) {
      unawaited(pause());
    } else {
      _checkpoint();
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
    if (_lastOptions == _audioSettings) return;
    _lastOptions = _audioSettings;
    if (!preferences.resumeOnFocus) _cancelResume();
    _syncRemote();
    if (current?.isAudius == true && _nativeSent) {
      unawaited(_send('setAudioOptions', _audioOptions));
    } else if (current?.isYouTube == true) {
      _applyVideoSpeed();
    }
  }

  void _configureCache() {
    final (limit, save, metered, wifi) = _networkSettings;
    // Until Android delivers the initial network snapshot use the smaller response.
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

  static const _audioSpeeds = [.5, .75, 1.0, 1.25, 1.5, 1.75, 2.0];
  List<double> get speeds =>
      current?.isYouTube == true ? _videoSpeeds : _audioSpeeds;
  double get speed => current?.isYouTube == true && _videoReady
      ? _videoSpeed
      : speeds.contains(preferences.speed)
      ? preferences.speed
      : 1;

  void setSpeed(double rate) {
    if (!speeds.contains(rate)) return;
    preferences.speed = rate;
    notifyListeners();
  }

  void videoRates(YouTubePlayback player, List<double> rates) {
    if (player != _video || _disposed) return;
    final available = rates.where((v) => v >= .25 && v <= 2).toSet().toList()
      ..sort();
    if (listEquals(_videoSpeeds, available)) return;
    _videoSpeeds = List.unmodifiable(available);
    if (_videoReady) _applyVideoSpeed();
    notifyListeners();
  }

  void videoRateChanged(YouTubePlayback player, double rate) {
    if (player != _video || !_videoReady || !_videoSpeeds.contains(rate))
      return;
    _videoSpeed = rate;
    preferences.speed = rate;
    notifyListeners();
  }

  void _applyVideoSpeed() {
    final rate = preferences.speed;
    if (!_videoSpeeds.contains(rate) || _videoSpeed == rate) return;
    unawaited(
      _videoCommand((video) async {
        if (video is MusicRatePlayback)
          await (video as MusicRatePlayback).setRate(rate);
      }),
    );
  }

  void _restoreSession() {
    final session = _library.readSession(_queue);
    if (session == null) {
      _queue.clear();
      return;
    }
    index = session.index;
    final track = _queue[index];
    duration = session.duration;
    position.value = session.position;
    shuffle = session.shuffle;
    repeat = session.repeat;
    _isolated = _queue.any((t) => t.isYouTube);
    _resetOrder();
    _lastCheckpoint = position.value;
    _onActiveTrackChanged();
    _clearedUpcoming = session.clearedUpcoming;
    if (history.isNotEmpty && _sameTrack(history.first, track))
      _recordedContext = _contextId;
  }

  void _trackProgress() {
    if (_youtubePublished &&
        (position.value - _publishedPosition).abs() >= 5000) {
      _syncYouTube();
    }
    if (_resumeEnabled && (position.value - _lastCheckpoint).abs() >= 5000) {
      _checkpoint();
    }
  }

  void _checkpoint() {
    if (!_resumeEnabled || _disposed || !_storage.isOpen) return;
    final track = current;
    _lastCheckpoint = position.value;
    _save('session', <String, Object>{
      if (track != null) ...{
        'id': track.id,
        'provider': track.provider,
        'index': index,
        'position': _ended ? 0 : position.value,
        'duration': duration,
        'shuffle': shuffle,
        'repeat': repeat,
        'clearedUpcoming': _clearedUpcoming,
      },
    });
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
      );

  void _save(String key, Object value) {
    _library.save(key, value).catchError((Object error) {
      if (!_disposed) {
        storageFailed = true;
        notifyListeners();
      }
    });
  }

  int get videoRequest => _videoRequest;
  bool get videoCanAttach => _videoCanAttach;
  bool get needsVideoPresentation =>
      current?.isYouTube == true &&
      _videoCanAttach &&
      _presentedRequest != _videoRequest;
  bool get videoExternal => _videoExternal;

  void videoPresented() => _presentedRequest = _videoRequest;

  void _setLoading(bool value) {
    loading = value;
    if (!value) {
      _watchdog?.cancel();
      _watchdog = null;
    } else {
      _watchdog ??= Timer(_loadLimit, _failure);
    }
  }

  // AVPlayer may still report playing after its media clock stops.
  // Use one coarse timer, not a timer per tick.
  void _watchProgress() {
    if (_progressWatchdog != null || _playback is AndroidMusicPlayback) return;
    _lastProgress = position.value;
    _progressWatchdog = Timer.periodic(_loadLimit, (_) {
      if (!playing || _disposed) {
        _stopProgressWatchdog();
      } else if (_lastProgress == position.value) {
        _failure();
      } else {
        _lastProgress = position.value;
      }
    });
  }

  void _stopProgressWatchdog() {
    _progressWatchdog?.cancel();
    _progressWatchdog = null;
  }

  void _failure() {
    if (_disposed || current == null || failed) return;
    if (current!.isAudius) {
      _recoverOnReconnect = _offline && (playing || loading || _audioIntent);
      _audioIntent = _waitingForRelated = false;
      _checkpoint();
    }
    _stopProgressWatchdog();
    _setLoading(false);
    failed = true;
    playing = _videoWantsPlay = false;
    if (current!.isYouTube) {
      unawaited(_closeVideo());
    } else {
      unawaited(_send('pause'));
    }
    MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
    notifyListeners();
  }

  bool _active(int request) => !_disposed && request == _request;

  Future<void> _send(String method, [Object? argument]) async {
    final request = _request;
    try {
      await _playback.send(method, argument).timeout(_loadLimit);
    } on Exception {
      if (_active(request)) _failure();
    }
  }

  Future<void> _videoCommand(
    Future<void> Function(YouTubePlayback) send,
  ) async {
    final player = _video;
    if (player == null || !_videoReady) return;
    try {
      await send(player).timeout(_loadLimit);
    } on Exception {
      if (player == _video) _failure();
    }
  }

  Future<void>? _closeVideo() {
    final player = _video;
    if (player == null) return _closingVideo;
    _video = null;
    _videoReady = false;
    _videoSpeed = 1;
    _pendingVideoSeek = null;
    // A second selection can arrive while the first WebView is still closing.
    return _closingVideo = player.close().whenComplete(
      () => _closingVideo = null,
    );
  }

  bool attachVideo(int request, YouTubePlayback player) {
    if (_disposed ||
        !_videoCanAttach ||
        _backgrounded ||
        current?.isYouTube != true ||
        request != _videoRequest ||
        failed ||
        _video != null)
      return false;
    _video = player;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 40), _failure);
    videoPresented();
    return true;
  }

  void videoUnavailable(int request, {bool external = false}) {
    if (request != _videoRequest || current?.isYouTube != true) return;
    _videoExternal = external;
    _failure();
  }

  /// Explicitly detach a transport without discarding the queue or position.
  void hideVideo(int request, {YouTubePlayback? player}) {
    if (_disposed ||
        request != _videoRequest ||
        current?.isYouTube != true ||
        (player != null && player != _video))
      return;
    _checkpoint();
    _cancelResume();
    _pausedDuringStart = true;
    _videoCanAttach = false;
    videoPresented();
    unawaited(_closeVideo());
    _videoWantsPlay = playing = false;
    _setLoading(false);
    MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
    notifyListeners();
  }

  void videoReady(YouTubePlayback player) {
    if (player != _video || _disposed || _videoReady) return;
    _videoReady = true;
    _applyVideoSpeed();
    if (sleepTimer.value.windDownFactor > 0)
      _applyFade(sleepTimer.value.windDownFactor);
    final target = _pendingVideoSeek;
    _pendingVideoSeek = null;
    if (target != null) {
      unawaited(_videoCommand((video) => video.seek(target)));
    }
    if (_videoWantsPlay && !MediaAudioCoordinator.instance.musicBlocked) {
      if (_playback is AndroidMusicPlayback) _syncYouTube();
      // Cold WebView startup and the first media buffer have separate deadlines.
      _watchdog?.cancel();
      _watchdog = Timer(_loadLimit, _failure);
      unawaited(_videoCommand((video) => video.play()));
    } else {
      _setLoading(false);
      notifyListeners();
    }
  }

  void videoUpdate(YouTubePlayback player, int state, int offset, int total) {
    if (_disposed || player != _video || !_videoReady || failed) return;
    if (MediaAudioCoordinator.instance.musicBlocked ||
        (_pausedDuringStart && state != 2)) {
      if (state == 1) unawaited(_videoCommand((video) => video.pause()));
      return;
    }
    if (state == 0) {
      if (total > 0) duration = total;
      if (!_ended) _finish(advance: _videoWantsPlay);
      return;
    }
    final was = (playing, loading, duration);
    if (total > 0) duration = total;
    if (state != -1 && state != 5 && duration > 0) {
      final next = offset.clamp(0, duration);
      if (state == 3 && loading && next > position.value) {
        _watchdog?.cancel();
        _watchdog = null;
      }
      position.value = next;
    }
    if (state == 1) {
      _pausedDuringStart = _ended = false;
      _videoWantsPlay = true;
    } else if (state == 2) {
      _pausedDuringStart = false;
      _videoWantsPlay = false;
      _checkpoint();
      MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
    }
    playing = state == 1;
    _setLoading(state == 3 || (_videoWantsPlay && !playing));
    if (_youtubePublished &&
        state == 2 &&
        was.$1 == playing &&
        was.$2 == loading) {
      _syncYouTube();
    }
    if (playing && !was.$1) _recordPlaying();
    _checkEndOfTrackWindDown();
    if (was != (playing, loading, duration)) notifyListeners();
  }

  bool _youtubePublished = false;
  int _publishedPosition = 0;

  void _syncYouTube() {
    final track = current;
    if (track == null || !track.isYouTube || failed || _ended || !_videoReady) {
      if (_youtubePublished) {
        _youtubePublished = false;
        unawaited(_send('clearYouTube'));
      }
      return;
    }
    _youtubePublished = true;
    _publishedPosition = position.value;
    unawaited(
      _send('youtubeState', {
        'request': _request,
        'title': track.title,
        'artist': track.artist,
        'art': track.art,
        'position': _publishedPosition,
        'duration': duration,
        'playing': playing,
        'loading': loading,
        'speed': speed,
        'canSkip': _queue.length > 1,
      }),
    );
  }

  void _syncRemote() {
    final remote = _remote;
    if (remote == null) return;
    final track = current;
    if (track == null || !track.isAudius || !_nativeSent || failed) {
      remote.clear();
      return;
    }
    remote.update(
      track: track,
      position: position.value,
      duration: duration,
      playing: playing,
      speed: speed,
      canSkip: _queue.length > 1,
    );
  }

  Future<void> _remoteCommand(String command, Object? argument) async {
    if (_disposed) return;
    if (command == 'online' && argument is bool) {
      _setOnline(argument);
      return;
    }
    if (!_youtubePublished && !_nativeSent) return;
    if (failed &&
        (current?.isAudius != true ||
            !const {
              'play',
              'toggle',
              'next',
              'previous',
              'stop',
            }.contains(command)))
      return;
    switch (command) {
      case 'play':
        if (!playing && !loading) await toggle();
      case 'pause':
        await pause();
      case 'toggle':
        await toggle();
      case 'next':
        await next();
      case 'previous':
        await previous();
      case 'stop':
        await stop();
      case 'seek':
        if (argument is int) await seek(argument);
      case 'interruptionBegan':
        MediaAudioCoordinator.instance.cancelMusicResume();
        _interrupted ??= _captureResume();
        await _pauseForFocus();
      case 'interruptionEnded':
        final resume = _interrupted;
        _interrupted = null;
        if (argument == true) await resume?.call();
      case 'disconnected':
        if (preferences.pauseOnDisconnect) await pause();
    }
  }

  void _cancelResume() {
    _interrupted = null;
    _recoverOnReconnect = _waitingForRelated = false;
    MediaAudioCoordinator.instance.cancelMusicResume();
  }

  // The foreground service can outlive the Flutter engine. Its first live
  // snapshot wins over the disk checkpoint, never over a new user selection.
  void _reconnect(Map state) {
    _canReconnect = false;
    final request = state['request'];
    if (request is! int || state['id'] == '') return;
    final tracks = MusicLibraryStore.decodeTracks(state['tracks']);
    if (tracks.isEmpty || tracks.any((track) => !track.isAudius)) return;
    final isolated = state['isolated'] == true;
    final at = state['index'];
    if (at is! int ||
        at < 0 ||
        at >= tracks.length ||
        tracks[at].id != state['id']) {
      return;
    }
    _request = request;
    _nativeSent = true;
    _nativeCanSkip = isolated && _queue.length > 1;
    if (isolated &&
        _isolated &&
        current?.isAudius == true &&
        current?.id == state['id']) {
      return;
    }
    final same =
        current != null && _sameTrack(current!, tracks[at]) && index == at;
    _queue
      ..clear()
      ..addAll(tracks);
    _isolated = isolated;
    index = at;
    _autoQueued.clear();
    _played.clear();
    _remaining.clear();
    _videoCanAttach = false;
    if (!same) _onActiveTrackChanged();
    _queueRevision++;
    if (_resumeEnabled) _save('queue', MusicLibraryStore.encodeTracks(_queue));
  }

  void _setOnline(bool online) {
    _offline = !online;
    if (!online || !_recoverOnReconnect) return;
    _recoverOnReconnect = false;
    if (failed &&
        MediaAudioCoordinator.instance.activeOwner == MediaAudioOwner.none &&
        current?.isAudius == true) {
      unawaited(toggle());
    }
  }

  void _update(Map state) {
    if (_disposed) return;
    final command = state['youtubeCommand'];
    if (command is String) {
      if (_youtubePublished)
        unawaited(_remoteCommand(command, state['position']));
      return;
    }
    final audioCommand = state['remoteCommand'];
    if (audioCommand is String) {
      if (_nativeSent &&
          current?.isAudius == true &&
          state['request'] == _request) {
        unawaited(_remoteCommand(audioCommand, state['position']));
      }
      return;
    }
    if (state['online'] case final bool online) {
      _setOnline(online);
      if (!state.containsKey('metered')) return;
    }
    if (state['metered'] is bool && state['wifi'] is bool) {
      _metered = state['metered'];
      _wifi = state['wifi'];
      _configureCache();
      return;
    }
    final attaching = _canReconnect && state.containsKey('tracks');
    if (attaching) _reconnect(state);
    final id = state['id'];
    final request = state['request'];
    if (!_nativeSent ||
        current?.isAudius != true ||
        (request != null && request != _request))
      return;
    if (id == null || id == '') {
      if (index >= 0 && !_awaitingNative) _reset();
      return;
    }
    if (failed) return;
    final interrupted =
        MediaAudioCoordinator.instance.musicBlocked || _backgroundAudioBlocked;
    if (interrupted &&
        (state['playing'] == true ||
            state['loading'] == true ||
            state['playWhenReady'] == true)) {
      unawaited(_send('pause'));
      if (!attaching) return;
    }
    var next = _isolated ? index : state['index'] as int;
    if (next < 0 ||
        next >= _queue.length ||
        !_queue[next].isAudius ||
        _queue[next].id != id) {
      next = _queue.indexWhere((t) => t.isAudius && t.id == id);
      if (next < 0) return;
    }
    if ((_isolated || _awaitingNative) && current != null && next != index)
      return;
    _awaitingNative = false;
    final was = (index, playing, loading, shuffle, repeat, duration);
    final changed = index != next;
    final wasLast = _lastInOrder;
    _lastInOrder = state['lastInOrder'] == true;
    if (!_isolated) {
      final shuffled = state['shuffle'] == true;
      if (shuffle != shuffled || attaching) {
        _played.clear();
        if (state['played'] case final List played when shuffled) {
          for (final i in played.whereType<int>()) {
            if (i >= 0 && i < _queue.length && i != next)
              _played.add(_queue[i]);
          }
        }
      } else if (changed && shuffled) {
        final previous = _played.indexOf(_queue[next]);
        if (previous >= 0) {
          _played.removeRange(previous, _played.length);
        } else {
          _played.add(current!);
        }
      }
      shuffle = shuffled;
      repeat = state['repeat'] as int;
    }
    index = next;
    if (changed) {
      _autoQueued.remove(current);
      _refreshedStream = false;
      position.value = 0;
      duration = current!.seconds * 1000;
      _onActiveTrackChanged();
    }
    if (state['error'] != null) {
      if (state['expired'] == true &&
          !_refreshedStream &&
          !interrupted &&
          !_pausedDuringStart &&
          (playing || loading || _audioIntent)) {
        _refreshedStream = true;
        unawaited(_select(_queue, index, retryAudio: true, radio: _radio));
        return;
      }
      return _failure();
    }
    final total = state['duration'] as int;
    if (total > 0) {
      duration = total;
    } else if (duration <= 0) {
      duration = current!.seconds * 1000;
    }
    position.value = (state['position'] as int).clamp(0, duration);
    _audioIntent =
        !interrupted && !_pausedDuringStart && state['playWhenReady'] == true;
    if (state['ended'] == true) {
      if (!_ended)
        _finish(advance: !attaching && !interrupted && !_pausedDuringStart);
      return;
    }
    _ended = false;
    if (state['playing'] != true && state['loading'] != true)
      _pausedDuringStart = false;
    _setLoading(
      !interrupted && state['loading'] == true && !_pausedDuringStart,
    );
    playing =
        !interrupted &&
        state['playing'] == true &&
        !_pausedDuringStart &&
        !loading;
    if (!playing && _progressWatchdog != null) _stopProgressWatchdog();
    if (playing && (changed || !was.$2)) _recordPlaying();
    if (!wasLast && _lastInOrder && playing && !changed && was.$2) {
      _maybeTriggerAutoplay();
    }
    if (attaching ||
        changed ||
        (was.$2 && !playing) ||
        was.$4 != shuffle ||
        was.$5 != repeat) {
      _checkpoint();
    }
    _checkEndOfTrackWindDown();
    if (attaching ||
        was != (index, playing, loading, shuffle, repeat, duration)) {
      notifyListeners();
    }
  }

  void _recordPlaying() {
    final track = current!;
    if (track.isAudius) _watchProgress();
    if (MediaAudioCoordinator.instance.activeOwner != MediaAudioOwner.music) {
      unawaited(MediaAudioCoordinator.instance.claimForMusic());
    }
    if (preferences.listenHistory && _recordedContext != _contextId) {
      _recordedContext = _contextId;
      history.removeWhere((t) => _sameTrack(t, track));
      history.insert(0, track);
      if (history.length > 100) history.removeLast();
      playCounts[track.id] = (playCounts[track.id] ?? 0) + 1;
      _tasteRevision++;
      _save('history', MusicLibraryStore.encodeTracks(history));
      _save('playCounts', playCounts);
    }
    _maybeTriggerAutoplay();
  }

  void _onActiveTrackChanged() {
    _stopProgressWatchdog();
    final context = ++_contextId;
    final track = current!;
    final savedOffset = _storage.get(
      'music.offset.${track.provider}.${track.id}',
    );
    _lyricsOffsetMs = savedOffset is int ? savedOffset.clamp(-5000, 5000) : 0;
    _clearedUpcoming = false;
    if (sleepTimer.value.endOfTrack && sleepTimer.value.windDownFactor > 0) {
      if (track.isAudius) unawaited(_setVolume(1));
      sleepTimer.value = const SleepTimerState(active: true, endOfTrack: true);
    }
    lyricsNotifier.value = null;
    relatedNotifier.value = const [];
    lyricsLoadingNotifier.value = relatedLoadingNotifier.value = false;
    if (catalog.usesInjectedClient) return;
    unawaited(_loadLyrics(forceRefresh: false));
    unawaited(_loadRelated(context, track));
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
      if (_waitingForRelated &&
          _ended &&
          MediaAudioCoordinator.instance.activeOwner == MediaAudioOwner.none &&
          _autoplay &&
          !_clearedUpcoming &&
          repeat == 0) {
        final at = _queue.length;
        _extendQueue(8);
        if (_queue.length > at) await skipTo(at);
      } else if (_radio && !_clearedUpcoming) {
        _extendQueue(15);
      } else {
        _maybeTriggerAutoplay();
      }
    } on Exception {
      // Related tracks are optional and must never interrupt playback.
    } finally {
      if (!_disposed && _contextId == context) {
        _waitingForRelated = false;
        relatedLoadingNotifier.value = false;
      }
    }
  }

  void _maybeTriggerAutoplay() {
    if (_autoplay &&
        !_clearedUpcoming &&
        playing &&
        repeat == 0 &&
        !sleepTimer.value.endOfTrack &&
        (shuffle
            ? (_isolated ? _remaining.isEmpty : _lastInOrder)
            : index == _queue.length - 1)) {
      _extendQueue(8);
    }
  }

  List<MusicTrack> _recommendations() =>
      MusicRecommendationEngine.queueRecommendations(
        current: current!,
        queue: _queue,
        related: relatedNotifier.value,
      );

  void _extendQueue(int limit) {
    final tracks = _recommendations();
    if (tracks.isEmpty) return;
    for (final track in tracks.take(limit)) {
      _queue.add(track);
      if (!_radio) _autoQueued.add(track);
      if (_isolated && shuffle) {
        _remaining.insert(Random().nextInt(_remaining.length + 1), track);
      } else if (!_isolated && _nativeSent && !failed) {
        unawaited(_send('append', _media(track)));
      }
    }
    _saveQueue();
    notifyListeners();
  }

  Future<void> start(List<MusicTrack> tracks, int at) =>
      _select(tracks, at, radio: false, resetOrder: true);

  Future<void> playCollection(
    List<MusicTrack> tracks, {
    bool shuffled = false,
  }) {
    if (tracks.isEmpty || _disposed) return Future.value();
    shuffle = shuffled && tracks.length > 1;
    final first = shuffle ? Random().nextInt(tracks.length) : 0;
    return _select(tracks, first, resetOrder: true);
  }

  Future<void> startRadio(MusicTrack seed) =>
      _select([seed], 0, radio: true, resetOrder: true);

  Future<void> _select(
    List<MusicTrack> tracks,
    int at, {
    bool radio = false,
    bool resetOrder = false,
    bool retryVideo = false,
    bool retryAudio = false,
  }) async {
    if (_disposed || at < 0 || at >= tracks.length) return;
    _cancelResume();
    final stopAudio =
        _nativeSent || (_canReconnect && _playback is AndroidMusicPlayback);
    _canReconnect = _audioIntent = _lastInOrder = false;
    final request = ++_request;
    if (stopAudio &&
        sleepTimer.value.windDownFactor > 0 &&
        tracks[at].isYouTube) {
      unawaited(_send('setVolume', 1.0));
    }
    final closing = _closeVideo();
    _videoSpeeds = const [];
    _videoCanAttach = false;
    _videoRequest++;
    videoPresented();
    _pausedDuringStart = false;
    _radio = radio;
    if (!retryAudio) _refreshedStream = false;
    final cleared = retryAudio && _clearedUpcoming;
    _clearedUpcoming = cleared;
    if (!identical(tracks, _queue)) {
      // A playlist can repeat a song. Each occurrence needs a stable identity
      // for drag keys and shuffle history even when the catalog reuses objects.
      final seen = <MusicTrack>{};
      _autoQueued.clear();
      _queue.clear();
      for (final item in tracks) {
        _queue.add(
          seen.add(item) ? item : MusicTrack.fromStorage(item.toMap())!,
        );
      }
    }
    index = at;
    final track = current!;
    _isolated = _queue.any((item) => item.isYouTube);
    _autoQueued.remove(track);
    if (resetOrder) _resetOrder();
    _awaitingNative = track.isAudius;
    _nativeSent = false;
    final stopping = stopAudio && track.isYouTube ? _send('stop') : null;
    if (stopAudio && track.isAudius) unawaited(_send('pause'));
    _videoWantsPlay = track.isYouTube;
    _videoExternal = _ended = playing = failed = false;
    if (!retryVideo && !retryAudio) {
      duration = track.seconds * 1000;
      position.value = 0;
    }
    if (!identical(tracks, _queue)) {
      _saveQueue();
    } else {
      _checkpoint();
    }
    _setLoading(false);
    _setLoading(true);
    _onActiveTrackChanged();
    if (retryAudio) _clearedUpcoming = cleared;
    if ((retryVideo || retryAudio) &&
        history.isNotEmpty &&
        _sameTrack(history.first, track)) {
      _recordedContext = _contextId;
    }
    final audioClaim = track.isAudius ? _claim(request) : null;
    notifyListeners();
    await closing;
    await stopping;
    if (!_active(request) || failed) return;
    if (audioClaim != null) {
      await audioClaim;
    } else if (!_pausedDuringStart) {
      await _claim(request);
    }
    if (!_active(request) || failed) return;
    if (track.isYouTube) {
      _videoCanAttach = !_pausedDuringStart;
      if (_videoCanAttach) _videoRequest++;
      notifyListeners();
      return;
    }
    await _startAudio(request);
  }

  Future<void> _startAudio(int request) async {
    _nativeSent = _awaitingNative = true;
    _nativeCanSkip = _queue.length > 1;
    await _send('setQueue', {
      'canSkip': _nativeCanSkip,
      'request': request,
      'position': position.value,
      ..._audioOptions,
      'tracks': _isolated ? [_media(current!)] : _queue.map(_media).toList(),
      'index': _isolated ? 0 : index,
      'isolated': _isolated,
      'shuffle': !_isolated && shuffle,
      'repeat': _isolated ? 0 : repeat,
      'paused': _pausedDuringStart,
      'sleepAtEnd': sleepTimer.value.endOfTrack,
    });
    if (!_active(request) || failed) return;
    if (_pausedDuringStart) await _send('pause');
  }

  Map<String, dynamic> _media(MusicTrack track) {
    assert(track.isAudius);
    return track.toMap()..['url'] = track.url;
  }

  void _saveQueue() {
    _queueRevision++;
    if (_nativeSent &&
        _isolated &&
        !failed &&
        _nativeCanSkip != (_queue.length > 1)) {
      _nativeCanSkip = _queue.length > 1;
      if (_playback is AndroidMusicPlayback) {
        unawaited(_send('canSkip', _nativeCanSkip));
      }
    }
    if (!_resumeEnabled) return;
    _save('queue', MusicLibraryStore.encodeTracks(_queue));
    _checkpoint();
  }

  void _reset() {
    _cancelResume();
    _canReconnect = _audioIntent = _lastInOrder = false;
    _request++;
    _contextId++;
    _awaitingNative = _videoWantsPlay = false;
    _videoSpeeds = const [];
    _nativeSent = _videoCanAttach = false;
    _stopProgressWatchdog();
    _setLoading(false);
    unawaited(_closeVideo());
    cancelSleepTimer();
    index = -1;
    _queue.clear();
    _autoQueued.clear();
    _resetOrder();
    _saveQueue();
    position.value = duration = 0;
    playing = failed = _ended = false;
    lyricsNotifier.value = null;
    relatedNotifier.value = const [];
    lyricsLoadingNotifier.value = relatedLoadingNotifier.value = false;
    MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
    notifyListeners();
  }

  Future<void> stop() async {
    final stopNative =
        _nativeSent || (_canReconnect && _playback is AndroidMusicPlayback);
    _reset();
    if (stopNative) await _send('stop');
  }

  Future<bool> _claim(int request) async {
    final focus = MediaAudioCoordinator.instance;
    if (_backgrounded &&
        (current?.isYouTube == true || _backgroundAudioBlocked)) {
      await pause();
      return false;
    }
    try {
      await focus.claimForMusic().timeout(_loadLimit);
    } on TimeoutException {
      if (_active(request)) _failure();
      return false;
    }
    if (!_active(request) || failed) return false;
    if (focus.activeOwner == MediaAudioOwner.music) return true;
    if (focus.activeOwner == MediaAudioOwner.none && !_pausedDuringStart) {
      _failure();
      return false;
    }
    if (!_pausedDuringStart && loading) {
      _pausedDuringStart = true;
      _videoWantsPlay = false;
      _setLoading(false);
      notifyListeners();
    }
    return false;
  }

  Future<void> Function()? _captureResume() {
    final track = current;
    if (_disposed || !playing || !preferences.resumeOnFocus || track == null)
      return null;
    final frame = _video;
    if (track.isYouTube && (frame == null || !_videoReady)) return null;
    final request = _request;
    return () async {
      if (!_active(request) ||
          current != track ||
          (track.isYouTube && (!identical(frame, _video) || !_videoReady)) ||
          !preferences.resumeOnFocus ||
          playing ||
          loading ||
          failed ||
          _ended ||
          MediaAudioCoordinator.instance.activeOwner != MediaAudioOwner.none)
        return;
      await toggle();
    };
  }

  Future<void> pause() {
    _cancelResume();
    return _pauseForFocus();
  }

  Future<void> _pauseForFocus() async {
    _recoverOnReconnect = _waitingForRelated = false;
    if (!playing && !loading && !_audioIntent) return;
    _audioIntent = false;
    _checkpoint();
    final request = _request;
    if (current?.isYouTube == true) {
      _pausedDuringStart = true;
      _videoWantsPlay = playing = false;
      if (_video == null) {
        _videoCanAttach = false;
        videoPresented();
      }
      _setLoading(false);
      notifyListeners();
      await _videoCommand((player) => player.pause());
    } else {
      _pausedDuringStart = true;
      playing = false;
      _setLoading(false);
      notifyListeners();
      _stopProgressWatchdog();
      if (_nativeSent) await _send('pause');
    }
    if (_active(request)) {
      MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
      if (failed && MediaAudioCoordinator.instance.musicBlocked) {
        throw StateError('Music pause was not acknowledged');
      }
    }
  }

  Future<void> toggle() async {
    final track = current;
    if (track == null) return;
    _cancelResume();
    _canReconnect = false;
    if (failed && track.isAudius) {
      _refreshedStream = false;
      return _select(_queue, index, radio: _radio, retryAudio: true);
    }
    if (failed && track.isYouTube) {
      return _select(_queue, index, radio: _radio, retryVideo: true);
    }
    if (failed || _ended) return skipTo(index);
    if (playing || loading) return pause();
    final request = _request;
    _pausedDuringStart = false;
    _setLoading(true);
    notifyListeners();
    if (_closingVideo != null) {
      await _closingVideo;
      if (!_active(request) || _pausedDuringStart) return;
    }
    if (!await _claim(request) || _pausedDuringStart) return;
    if (track.isYouTube) {
      _videoWantsPlay = true;
      if (_video == null) {
        _videoSpeeds = const [];
        _videoCanAttach = true;
        _videoRequest++;
        notifyListeners();
      } else if (_videoReady) {
        await _videoCommand((player) => player.play());
      }
    } else if (!_nativeSent) {
      await _startAudio(request);
    } else {
      await _send('play');
    }
  }

  void _finish({bool advance = true}) {
    _audioIntent = false;
    _ended = true;
    _stopProgressWatchdog();
    playing = _videoWantsPlay = false;
    _setLoading(false);
    position.value = duration;
    _checkpoint();
    MediaAudioCoordinator.instance.release(MediaAudioOwner.music);
    if (sleepTimer.value.endOfTrack) {
      cancelSleepTimer();
    } else if (!advance) {
      notifyListeners();
      return;
    } else if (!_isolated &&
        repeat == 0 &&
        _autoplay &&
        !_clearedUpcoming &&
        (shuffle ? _lastInOrder : index == _queue.length - 1)) {
      _waitingForRelated = relatedLoadingNotifier.value;
      final at = _queue.length;
      _extendQueue(8);
      if (_queue.length > at) {
        unawaited(skipTo(at));
        return;
      }
    } else if (shuffle &&
        repeat == 0 &&
        _autoplay &&
        !_clearedUpcoming &&
        (!_isolated || _remaining.isEmpty) &&
        relatedNotifier.value.isNotEmpty) {
      final fresh = _recommendations();
      if (fresh.isNotEmpty) {
        // A fresh shuffle cycle must not put the completed playlist back in rotation.
        unawaited(
          _select(fresh.take(8).toList(growable: false), 0, resetOrder: true),
        );
        return;
      }
    } else if (_isolated) {
      if (repeat == 1) {
        unawaited(_select(_queue, index));
        return;
      }
      if (repeat == 2 ||
          (shuffle ? _remaining.isNotEmpty : index + 1 < _queue.length)) {
        unawaited(next());
        return;
      }
    }
    notifyListeners();
  }

  void _resetOrder() {
    _played.clear();
    _remaining.clear();
    if (!shuffle || !_isolated) return;
    for (var i = 0; i < _queue.length; i++) {
      if (i != index) _remaining.add(_queue[i]);
    }
    _remaining.shuffle();
  }

  Future<void> _skipAudio(String command) async {
    _cancelResume();
    final request = _request;
    if (MediaAudioCoordinator.instance.activeOwner != MediaAudioOwner.music &&
        !await _claim(request))
      return;
    if (!_active(request)) return;
    _pausedDuringStart = false;
    playing = false;
    _stopProgressWatchdog();
    _setLoading(true);
    notifyListeners();
    await _send(command);
  }

  Future<void> next() async {
    if (current == null) return;
    if (!_isolated && !failed && _nativeSent && !_awaitingNative)
      return _skipAudio('next');
    if (shuffle && _isolated) {
      if (_remaining.isEmpty) _resetOrder();
      if (_remaining.isNotEmpty) {
        _played.add(current!);
        return _select(_queue, _queue.indexOf(_remaining.removeLast()));
      }
    }
    return _select(_queue, (index + 1) % _queue.length);
  }

  Future<void> previous() async {
    if (current == null) return;
    if (!failed && !_ended && position.value > 3500) return seek(0);
    if (!_isolated && !failed && _nativeSent && !_awaitingNative)
      return _skipAudio('previous');
    if (shuffle && _played.isNotEmpty) {
      _remaining.add(current!);
      return _select(_queue, _queue.indexOf(_played.removeLast()));
    }
    return skipTo((index - 1) % _queue.length);
  }

  Future<void> seek(int ms) async {
    if (current == null || failed || duration <= 0) return;
    if (MediaAudioCoordinator.instance.musicBlocked) _cancelResume();
    final target = ms.clamp(0, duration);
    if (current!.isYouTube) {
      if (!_videoReady) {
        position.value = target;
        if (_video != null) _pendingVideoSeek = target;
        _checkpoint();
        return;
      }
      await _videoCommand((player) => player.seek(target));
    } else {
      if (!_nativeSent) {
        position.value = target;
      } else {
        final request = _request;
        final revision = ++_seekRevision;
        final track = current;
        await _send('seek', target);
        if (!_active(request) ||
            failed ||
            current != track ||
            revision != _seekRevision)
          return;
        _ended = false;
        position.value = target.clamp(0, duration);
        _syncRemote();
      }
      _checkpoint();
    }
  }

  Future<void> toggleShuffle() async {
    shuffle = !shuffle;
    _resetOrder();
    _checkpoint();
    notifyListeners();
    if (!_isolated && _nativeSent && !failed) await _send('shuffle', shuffle);
    if (!shuffle || _isolated) _maybeTriggerAutoplay();
  }

  Future<void> cycleRepeat() async {
    repeat = (repeat + 1) % 3;
    if (repeat != 0) _removeAutoplay();
    _checkpoint();
    notifyListeners();
    if (!_isolated && _nativeSent && !failed) await _send('repeat', repeat);
    if (repeat == 0) _maybeTriggerAutoplay();
  }

  Future<void> skipTo(int at) => start(_queue, at);

  bool _sameTrack(MusicTrack a, MusicTrack b) =>
      a.provider == b.provider && a.id == b.id;

  Future<void> _insert(MusicTrack track, {required bool next}) async {
    if (current == null) return start([track], 0);
    final existing = _queue.indexWhere((t) => _sameTrack(t, track));
    if (existing >= 0) {
      _autoQueued.remove(_queue[existing]);
      if (!next || existing == index) return;
      if (_isolated && shuffle) {
        _played.remove(_queue[existing]);
        _remaining.remove(_queue[existing]);
        _remaining.add(_queue[existing]);
      } else if (shuffle) {
        _played.remove(_queue[existing]);
      }
      final request = _request;
      final item = _queue[existing];
      await reorderQueue(existing, index + 1);
      if (_active(request) &&
          index + 1 < _queue.length &&
          _queue[index + 1] == item &&
          !_isolated &&
          shuffle &&
          _nativeSent &&
          !failed) {
        await _send('prioritize', index + 1);
        if (_active(request)) notifyListeners();
      }
      return;
    }
    final at = next ? index + 1 : _queue.length;
    _queue.insert(at, track);
    final isolate = track.isYouTube && !_isolated;
    if (isolate) {
      _isolated = true;
      _resetOrder();
      if (shuffle && next) {
        _remaining.remove(track);
        _remaining.add(track);
      }
    } else if (shuffle && _isolated) {
      _remaining.insert(
        next ? _remaining.length : Random().nextInt(_remaining.length + 1),
        track,
      );
    }
    _saveQueue();
    notifyListeners();
    if (failed || !_nativeSent) return;
    if (isolate) return _send('isolate');
    if (_isolated) return;
    if (next) return _send('insertAt', {'index': at, 'track': _media(track)});
    return _send('append', _media(track));
  }

  Future<void> playNext(MusicTrack track) => _insert(track, next: true);
  Future<void> append(MusicTrack track) => _insert(track, next: false);

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= _queue.length ||
        newIndex < 0 ||
        newIndex > _queue.length)
      return;
    final target = oldIndex < newIndex ? newIndex - 1 : newIndex;
    if (oldIndex == target) return;
    final moved = _queue.removeAt(oldIndex);
    _autoQueued.remove(moved);
    _queue.insert(target, moved);
    if (index == oldIndex) {
      index = target;
    } else if (oldIndex < index && target >= index) {
      index--;
    } else if (oldIndex > index && target <= index) {
      index++;
    }
    _saveQueue();
    notifyListeners();
    if (!_isolated && _nativeSent && !failed) {
      await _send('move', {'from': oldIndex, 'to': target});
    }
  }

  Future<void> clearUpNext() async {
    if (shuffle) {
      if (!hasUpcoming) return;
      _clearedUpcoming = true;
      final selected = current!;
      final keep = _played.toSet()..add(selected);
      final removed = !_isolated && _nativeSent && !failed
          ? [
              for (var i = _queue.length - 1; i >= 0; i--)
                if (!keep.contains(_queue[i])) i,
            ]
          : null;
      _queue.retainWhere(keep.contains);
      _remaining.clear();
      _autoQueued.clear();
      index = _queue.indexOf(selected);
      _saveQueue();
      notifyListeners();
      if (removed != null) await _send('clearUpNext', removed);
      return;
    }
    if (index < 0 || index + 1 >= _queue.length) return;
    _clearedUpcoming = true;
    _queue.removeRange(index + 1, _queue.length);
    _autoQueued.clear();
    _saveQueue();
    notifyListeners();
    if (!_isolated && _nativeSent && !failed) await _send('clearUpNext');
  }

  Future<void> remove(int at) async {
    if (at < 0 || at >= _queue.length || at == index) return;
    final removed = _queue.removeAt(at);
    _autoQueued.remove(removed);
    _remaining.remove(removed);
    _played.remove(removed);
    if (at < index) index--;
    _saveQueue();
    notifyListeners();
    if (!_isolated && _nativeSent && !failed) await _send('remove', at);
  }

  void _removeAutoplay() {
    if (_autoQueued.isEmpty) return;
    final selected = current!;
    if (!_isolated && _nativeSent && !failed) {
      final removed = [
        for (var i = _queue.length - 1; i >= 0; i--)
          if (_autoQueued.contains(_queue[i])) i,
      ];
      unawaited(_send('clearUpNext', removed));
    }
    _queue.removeWhere(_autoQueued.contains);
    _played.removeWhere(_autoQueued.contains);
    _remaining.removeWhere(_autoQueued.contains);
    _autoQueued.clear();
    index = _queue.indexOf(selected);
    _saveQueue();
  }

  void setAutoplay(bool enabled) {
    if (_autoplay == enabled) return;
    _autoplay = enabled;
    _save('autoplay', enabled);
    if (enabled) {
      _clearedUpcoming = false;
      _maybeTriggerAutoplay();
    } else {
      _waitingForRelated = false;
      _removeAutoplay();
    }
    notifyListeners();
  }

  void setPlayerStyle(MusicPlayerStyle style) {
    if (_playerStyle == style) return;
    _playerStyle = style;
    _save('playerStyle', style.name);
    notifyListeners();
  }

  void setBackgroundStyle(MusicBackgroundStyle style) {
    if (_backgroundStyle == style) return;
    _backgroundStyle = style;
    _save('backgroundStyle', style.name);
    notifyListeners();
  }

  void setLyricsOffset(int offsetMs) {
    _lyricsOffsetMs = offsetMs.clamp(-5000, 5000);
    final track = current;
    if (track != null)
      _save('offset.${track.provider}.${track.id}', _lyricsOffsetMs);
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

  Future<void> _setVolume(double gain) => current?.isYouTube == true
      ? _videoCommand((video) => video.setVolume(gain))
      : _send('setVolume', gain);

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
    if (_nativeSent) unawaited(_send('sleepAtEnd', true));
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepEndsAt = null;
    _sleepTotalDuration = Duration.zero;
    if (sleepTimer.value.active) {
      if (sleepTimer.value.endOfTrack && _nativeSent) {
        unawaited(_send('sleepAtEnd', false));
      }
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

  // --- Favorites, History & Playlists ---

  bool liked(MusicTrack track) => favorites.any((t) => _sameTrack(t, track));

  void favorite(MusicTrack track) {
    if (liked(track)) {
      favorites.removeWhere((t) => _sameTrack(t, track));
    } else {
      favorites.insert(0, track);
    }
    _tasteRevision++;
    _save('favorites', MusicLibraryStore.encodeTracks(favorites));
    notifyListeners();
  }

  void clearHistory() {
    history.clear();
    playCounts.clear();
    _tasteRevision++;
    _save('playCounts', const <String, int>{});
    _save('history', const <Map>[]);
    notifyListeners();
  }

  void createPlaylist(String name, [List<MusicTrack> initial = const []]) {
    final key = name.trim();
    if (key.isEmpty || playlists.containsKey(key)) return;
    playlists[key] = List<MusicTrack>.from(initial);
    _savePlaylists();
    notifyListeners();
  }

  void renamePlaylist(String oldName, String newName) {
    final trimmed = newName.trim();
    if (trimmed.isEmpty ||
        playlists.containsKey(trimmed) ||
        !playlists.containsKey(oldName)) {
      return;
    }
    final items = playlists.remove(oldName)!;
    playlists[trimmed] = items;
    _savePlaylists();
    notifyListeners();
  }

  void deletePlaylist(String name) {
    if (playlists.remove(name) != null) {
      _savePlaylists();
      notifyListeners();
    }
  }

  void editPlaylist(String name, MusicTrack track, {bool remove = false}) {
    final key = name.trim();
    if (key.isEmpty) return;
    final list = playlists[key];
    if (remove) {
      if (list == null || !list.any((t) => _sameTrack(t, track))) return;
      list.removeWhere((t) => _sameTrack(t, track));
    } else {
      if (list != null && list.any((t) => _sameTrack(t, track))) return;
      (playlists[key] ??= []).add(track);
    }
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
    SocialService.instance.setActivity('listening', null);
    _checkpoint();
    _disposed = true;
    if (_youtubePublished) unawaited(_send('clearYouTube'));
    _lifecycle?.dispose();
    preferences.dispose();
    _watchdog?.cancel();
    _stopProgressWatchdog();
    unawaited(_closeVideo());
    _sleepTicker?.cancel();
    _remote?.dispose();
    MediaAudioCoordinator.instance.unregisterMusicPauser(_pauseForFocus);
    _subscription.cancel();
    _playback.dispose();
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
