import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/content/browse/units.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/playback/policy.dart';
import 'package:kumaanime/features/content/playback/session.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

import '../presentation/watch_together/together_lobby.dart';
import '../services/playback_sync_service.dart';

final class TogetherSession extends ChangeNotifier with WidgetsBindingObserver {
  TogetherSession(this._signal);

  final RoomSignal _signal;
  final _time = Stopwatch()..start();
  PlaybackSyncService _clock = PlaybackSyncService();
  final _repo = ContentRepository.instance;
  late AppLocalizations _strings;
  RoomCall? _call;
  CatalogSession? _player;
  WatchSeed? _loaded;
  UnitCatalog? _episodes;
  Completer<void>? _cancel;
  Timer? _tick, _start;
  bool _disposed = false, _suspended = false, _watching = false;
  bool _opened = false, _sheet = false, _busy = false;
  bool _applying = false, _force = false, _reconciling = false;
  bool _hidden = false, _ducking = true, _automatic = true;
  bool _visible = false, _admitted = false;
  bool _restricted = false;
  int _connection = 0, _countdown = 0;
  int? _endedRevision;
  int? _autoPlayRevision;
  Duration? _stall;
  Duration? _lastSync;
  Duration _presenceAfter = Duration.zero;
  double? _appliedVolume;
  double _volume = currentUserSettings?.isMuted == true
      ? 0
      : currentUserSettings?.audioVolume ?? 1;
  String? _error;
  List<WatchEntry> _history = const [];

  TogetherState? get state => _clock.state;
  CatalogSession? get player => _player;
  List<WatchEntry> get history => _history;
  bool get watching => _watching;
  bool get opened => _opened;
  bool get available => state?.current != null;
  bool get busy =>
      _busy ||
      _suspended ||
      _disposed ||
      _reconciling ||
      _call?.controlling == true;
  bool get ready => state?.ready.contains(_signal.repository.owner) == true;
  bool get prepared =>
      !_suspended &&
      _admitted &&
      failure == null &&
      _player?.engine.ready == true &&
      ready;
  bool get automatic => _automatic;
  bool get ducking => _ducking;
  int get countdown => _countdown;
  double get volume => _volume;
  String? get failure =>
      _restricted ? 'standing_restricted' : _error ?? _player?.failure;
  bool get canRetry => !_restricted && (_player?.canRetry ?? true);
  bool get hasPrevious => _adjacent(-1) != null;
  bool get hasNext => _adjacent(1) != null || state?.queue.isNotEmpty == true;

  Future<void> open(
    BuildContext context,
    RoomCall call, {
    WatchSeed? seed,
  }) async {
    if (_disposed || _sheet || !call.room.together || !call.ready) return;
    _strings = AppLocalizations.of(context);
    if (_restricted) {
      AppNotification.warning(_strings.standingRestricted);
      return;
    }
    _call = call;
    final suggestion = seed ?? (_opened ? null : _signal.repository.watchSeed);
    _opened = _sheet = true;
    try {
      await showTogetherLobby(context, call, suggestion);
    } finally {
      _sheet = false;
    }
  }

  void update(Map<String, dynamic> data, Duration roundTrip) {
    if (_disposed || !_signal.room.together) return;
    final previous = state;
    final next = TogetherState.fromMap(data);
    if (!_clock.accept(next, roundTrip: roundTrip, elapsed: _time.elapsed)) {
      if (data['history'] != null &&
          next.current?.seed == previous?.current?.seed) {
        _history = watchEntries(data['history']);
        notifyListeners();
      }
      return;
    }
    _lastSync = _time.elapsed;
    final resumed = _suspended;
    _suspended = false;
    _restricted = false;
    final changed = previous?.current?.seed != next.current?.seed;
    final revisionChanged = next.revision != previous?.revision;
    if (data['history'] != null) _history = watchEntries(data['history']);
    if (_watching) {
      if (next.current == null) {
        _detach();
      } else if (_loaded != next.current?.seed) {
        unawaited(_load());
      } else {
        _force |= resumed || revisionChanged;
        _schedule();
        _step();
      }
    }
    if (changed ||
        resumed ||
        revisionChanged ||
        data.containsKey('history') ||
        !setEquals(previous?.ready, next.ready) ||
        !setEquals(previous?.buffering, next.buffering) ||
        !listEquals(previous?.queue, next.queue)) {
      notifyListeners();
    }
  }

  void suspend({bool restricted = false}) {
    if (_disposed || _suspended && restricted == _restricted) return;
    _restricted = restricted;
    _connection++;
    _suspended = true;
    _admitted = false;
    _start?.cancel();
    _clock = PlaybackSyncService();
    if (restricted) {
      _unload();
    } else {
      unawaited(_player?.engine.pause());
    }
    notifyListeners();
  }

  Future<bool> _send(String command, Map<String, dynamic> payload) async {
    if (_disposed || _suspended) return false;
    final connection = _connection;
    final sent = _time.elapsed;
    final response = await _signal.together(command, payload);
    if (_disposed || connection != _connection) return false;
    update(response, _time.elapsed - sent);
    return command == 'history' || state?.revision == response['revision'];
  }

  Future<bool> command(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    if (busy) return false;
    _busy = true;
    notifyListeners();
    try {
      return await _send(action, {
        if (!const {'history', 'vote', 'enqueue', 'remove'}.contains(action))
          'revision': state?.revision ?? 0,
        ...payload,
      });
    } on NovaMemberException catch (e) {
      if (!_disposed)
        AppNotification.warning(switch (e.code) {
          'already-exists' => _strings.caDuplicate,
          'aborted' || 'failed-precondition' => _strings.ntWatchChanged,
          'permission-denied' => _strings.nvpRights,
          'resource-exhausted' => _strings.grThrottled,
          _ => _strings.ntWatchError,
        });
      return false;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> choose(WatchSeed seed, {bool enqueue = false}) async {
    final ok = await command(enqueue ? 'enqueue' : 'select', {
      'contentId': seed.contentId,
      'unitId': seed.unitId,
    });
    if (ok && !enqueue && state?.current?.seed == seed) join();
    return ok;
  }

  void join() {
    if (_disposed || !available || _watching) return;
    _watching = true;
    _call!.addListener(_roomChanged);
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => _step());
    unawaited(_load());
  }

  void _unload() {
    _cancel?.complete();
    _cancel = null;
    _start?.cancel();
    _episodes?.dispose();
    _episodes = null;
    final old = _player;
    _player = null;
    old?.removeListener(_playerChanged);
    old?.dispose();
    _loaded = null;
    _admitted = false;
    _endedRevision = null;
    _autoPlayRevision = null;
    _appliedVolume = null;
    _stall = null;
    _presenceAfter = Duration.zero;
  }

  Future<void> _load() async {
    _unload();
    final seed = state!.current!.seed;
    _loaded = seed;
    final cancel = _cancel = Completer<void>();
    _error = null;
    _countdown = 0;
    notifyListeners();
    try {
      final item = await _repo.detail(
        seed.contentId,
        abortTrigger: cancel.future,
      );
      if (cancel.isCompleted) return;
      if (item.id != seed.contentId ||
          item.readable ||
          protectedMedia(item.data) ||
          item.data['offline'] == true) {
        throw const ContentFailure('rights');
      }
      final episodes = _episodes = UnitCatalog(item, _repo);
      final unit = await _repo.resolve(
        item.id,
        seed.unitId,
        abortTrigger: cancel.future,
      );
      if (cancel.isCompleted) return;
      if (unit.id != seed.unitId ||
          unit.sources.isEmpty ||
          !playableEpisode(item, unit)) {
        throw const ContentFailure('rights');
      }
      final lease = _call!.audioLease;
      if (lease == null || !lease.isActive)
        throw const ContentFailure('unavailable');
      MediaKit.ensureInitialized();
      final selected = episodes.episodes
          .where((e) => e.id == unit.id)
          .firstOrNull;
      final player = _player = CatalogSession(
        item: item,
        initial: ContentUnit.fromMap({...?selected?.data, ...unit.data}),
        episodes: episodes.episodes,
        callLease: lease,
        strings: _strings,
      );
      player.addListener(_playerChanged);
      notifyListeners();
      unawaited(_loadNeighbors(episodes, seed.unitId));
      await player.start();
    } on ContentFailure catch (error) {
      if (!cancel.isCompleted) _error = error.code;
    } on UnsupportedError {
      if (!cancel.isCompleted) _error = 'format';
    } on ArgumentError {
      if (!cancel.isCompleted) _error = 'format';
    } on Exception catch (error) {
      if (!cancel.isCompleted) {
        debugPrint('Together playback: ${error.runtimeType}');
        _error = 'unavailable';
      }
    }
    if (!cancel.isCompleted) _playerChanged();
  }

  Future<void> _loadNeighbors(UnitCatalog episodes, String unitId) async {
    int repeated = 0;
    while (episodes.nextPage != null && !episodes.failed) {
      final index = episodes.episodes.indexWhere((e) => e.id == unitId);
      if (index >= 0 && index + 1 < episodes.episodes.length) break;
      final before = episodes.all.length;
      await episodes.load();
      if (_episodes != episodes) return;
      if (before == episodes.all.length) {
        if (++repeated >= 3) break;
      } else {
        repeated = 0;
      }
    }
    if (_episodes == episodes) notifyListeners();
  }

  ContentUnit? _adjacent(int direction) {
    final episodes = _episodes?.episodes;
    if (episodes == null) return null;
    final index = episodes.indexWhere((e) => e.id == _loaded?.unitId);
    return index < 0 ? null : episodes.elementAtOrNull(index + direction);
  }

  void _playerChanged() {
    if (_disposed || !_watching) return;
    if (_player?.engine.ready == true) {
      _force = true;
      _adjustVolume();
    }
    _step();
    notifyListeners();
  }

  void _roomChanged() {
    if (_watching && !_disposed) _adjustVolume();
  }

  void _adjustVolume() {
    final call = _call!, engine = _player?.engine;
    if (engine == null || !engine.ready) return;
    final speaking =
        call.speaking ||
        (!call.deafened && call.members.any((m) => m.speaking));
    final value = _ducking && speaking ? _volume * .42 : _volume;
    if (_appliedVolume == value) return;
    _appliedVolume = value;
    unawaited(engine.setVolume(value));
  }

  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    _adjustVolume();
    notifyListeners();
  }

  void setDucking(bool value) {
    _ducking = value;
    _adjustVolume();
    notifyListeners();
  }

  void setAutomatic(bool value) {
    _automatic = value;
    notifyListeners();
  }

  void _schedule() {
    _start?.cancel();
    final left = _clock.remaining(_time.elapsed);
    if (left > 0) _start = Timer(Duration(milliseconds: left), _step);
  }

  void _step() {
    if (!_watching || _disposed || _suspended || !available) return;
    // Stop rendering until the next authenticated heartbeat after a long
    // network gap. The server clock still advances for other viewers.
    if (_time.elapsed - _lastSync! > const Duration(seconds: 10)) {
      if (_admitted) {
        _admitted = false;
        unawaited(_player?.engine.pause());
        notifyListeners();
      }
      return;
    }
    final remaining = (_clock.remaining(_time.elapsed) / 1000).ceil();
    if (_countdown != remaining) {
      _countdown = remaining;
      notifyListeners();
    }
    final player = _player;
    if (!_call!.ready || _hidden || !_visible) return;
    final eligible = failure == null && player?.engine.ready == true;
    if (failure != null || eligible || ready) {
      final stalled =
          player?.controls.snapshot.isBuffering == true ||
          player?.loading == true;
      if (stalled) {
        _stall ??= _time.elapsed;
      } else {
        _stall = null;
      }
      final buffering =
          _stall != null &&
          _time.elapsed - _stall! >= const Duration(seconds: 1);
      if (!busy && _time.elapsed >= _presenceAfter) {
        if (ready && failure != null || (!ready || !_admitted) && eligible) {
          unawaited(_presence('ready', eligible));
        } else if (ready &&
            state!.buffering.contains(_signal.repository.owner) != buffering) {
          unawaited(_presence('buffer', buffering));
        }
      }
    }
    if (player == null || !prepared || !player.engine.canPlay) {
      if (player?.controls.snapshot.isPlaying == true ||
          player?.controls.snapshot.isBuffering == true) {
        unawaited(player?.engine.pause());
      }
      return;
    }
    if (_autoPlayRevision == state!.revision && !busy && _call!.moderator) {
      _autoPlayRevision = null;
      unawaited(play(countdown: 3));
      return;
    }
    if (!_applying) unawaited(_follow(player));
  }

  Future<void> _presence(String action, bool enable) async {
    final seed = _loaded, revision = state!.revision;
    _reconciling = true;
    try {
      final applied = await _send(action, {
        'enable': enable,
        'revision': revision,
      });
      if (applied && action == 'ready' && _loaded == seed && _watching) {
        _admitted = enable && ready && _visible && !_hidden;
      }
    } on NovaMemberException catch (error) {
      if (_disposed || seed != _loaded || revision != state?.revision) return;
      _presenceAfter =
          _time.elapsed +
          Duration(seconds: error.code == 'resource-exhausted' ? 15 : 2);
      if (action == 'ready' && enable && error.code != 'aborted') {
        _error = error.code;
        notifyListeners();
      }
    } finally {
      _reconciling = false;
      if (!_disposed) {
        notifyListeners();
        if ((!_watching || !_visible || _hidden) &&
            ready &&
            (enable || action == 'buffer')) {
          unawaited(_presence('ready', false));
        } else if (_admitted && action == 'ready') {
          resync();
        }
      }
    }
  }

  Future<void> _follow(CatalogSession player) async {
    _applying = true;
    final engine = player.engine;
    final revision = state!.revision;
    bool current() =>
        _player == player &&
        prepared &&
        _watching &&
        _visible &&
        !_hidden &&
        state?.revision == revision &&
        engine.canPlay &&
        failure == null;
    try {
      final snap = player.controls.snapshot;
      final correction = _clock.correction(
        elapsed: _time.elapsed,
        local: snap.position,
        duration: snap.duration,
        buffering: snap.isBuffering,
        force: _force,
      );
      _force = false;
      final playing = snap.isPlaying || snap.isBuffering;
      if (playing && !correction.play) await engine.pause();
      if (!current()) return;
      if (correction.seek case final target?) await engine.seekTo(target);
      if (!current()) return;
      if ((snap.speed - correction.speed).abs() > .004)
        await engine.setSpeed(correction.speed);
      if (!current()) return;
      if (!playing && correction.play) await engine.play();
      if (!current()) return;
      if (state!.playing &&
          !correction.play &&
          _countdown == 0 &&
          _endedRevision != revision &&
          _call!.host &&
          !busy) {
        _endedRevision = revision;
        if (_automatic && !hasNext && _episodes?.loading == true) {
          _endedRevision = null;
          return;
        }
        if (_automatic && hasNext) {
          await stepEpisode(1, automatic: true);
        } else {
          await command('pause', {'position': snap.duration.inMilliseconds});
        }
      }
    } on Exception catch (error) {
      if (current()) {
        debugPrint('Together sync: ${error.runtimeType}');
        _error = 'unavailable';
        await engine.pause();
        if (_player == player) notifyListeners();
      }
    } finally {
      _applying = false;
    }
  }

  void resync() {
    _force = true;
    _step();
  }

  Future<void> retry() async {
    if (_watching && available && !busy) {
      if (_error != null && _player?.engine.ready == true) {
        _error = null;
        _playerChanged();
      } else {
        await _load();
      }
    }
  }

  Future<bool> play({int countdown = 0}) {
    if (!prepared || !available) return Future.value(false);
    final anchor = _clock.position(_time.elapsed);
    final position = anchor >= _player!.engine.duration
        ? Duration.zero
        : anchor;
    return command('play', {
      'position': position.inMilliseconds,
      'countdown': countdown,
    });
  }

  Future<bool> toggle() => state?.playing == true
      ? command('pause', {
          'position': _clock.position(_time.elapsed).inMilliseconds,
        })
      : play();

  Future<bool> seek(Duration target) {
    if (!prepared || !available) return Future.value(false);
    return command('seek', {
      'position': target.inMilliseconds.clamp(
        0,
        _player!.engine.duration.inMilliseconds,
      ),
    });
  }

  Future<void> stepEpisode(int direction, {bool automatic = false}) async {
    if (busy || !available || _player == null) return;
    final queued = direction > 0 && state!.queue.isNotEmpty;
    final next = _adjacent(direction);
    if (!queued && next == null) return;
    final resume = automatic || state!.playing;
    final ok = queued
        ? await command('advance')
        : await choose((contentId: _player!.item.id, unitId: next!.id));
    if (ok && resume && _watching && available && !state!.playing) {
      _autoPlayRevision = state!.revision;
      _step();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState status) {
    if (status == AppLifecycleState.hidden ||
        status == AppLifecycleState.paused) {
      _hidden = true;
      _admitted = false;
      if (ready && !_reconciling) unawaited(_presence('ready', false));
    } else if (status == AppLifecycleState.resumed) {
      _hidden = false;
      _force = true;
    }
    unawaited(_player?.lifecycle(status));
  }

  void setVisible(bool visible) {
    if (!_watching || _disposed || visible == _visible) return;
    _visible = visible;
    if (visible) {
      _force = true;
      scheduleMicrotask(_step);
    } else {
      _admitted = false;
      unawaited(_player?.engine.pause());
      unawaited(_player?.controls.setFullscreen(false));
      if (ready && !_reconciling) unawaited(_presence('ready', false));
    }
  }

  void leave() {
    if (!_watching || _disposed) return;
    _detach();
    if (ready && !_reconciling) unawaited(_presence('ready', false));
    notifyListeners();
  }

  void _detach() {
    _watching = false;
    _visible = _hidden = false;
    _call?.removeListener(_roomChanged);
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _unload();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_watching) _detach();
    super.dispose();
  }
}
