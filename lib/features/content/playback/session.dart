import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show PlatformException;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/services/watchSessionTracker.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../browse/catalog.dart' show selectUnits;
import '../content.dart';
import '../downloads/downloads.dart' show ContentDownloads;
import '../tracking/tracking.dart' show ContentTracking;
import 'captions.dart';
import 'engine.dart';
import 'policy.dart';

typedef PartyClock = ({bool playing, Duration position});
typedef PartyPublisher = void Function(bool playing, Duration position);

class _Controls extends NovaPlayerController {
  _Controls(this.session)
    : super(
        engine: session.engine,
        callLease: session._callLease,
        orientationService: session.engine.viewport,
        allowPortraitShell:
            currentUserSettings?.playerOrientation == 'portrait',
        skipDurationSeconds: currentUserSettings?.skipDuration ?? 10,
        availableSpeeds: currentUserSettings?.enableSuperSpeeds == true
            ? const [.5, .75, 1, 1.25, 1.5, 1.75, 2, 3, 4, 5, 8, 10]
            : const [.5, .75, 1, 1.25, 1.5, 1.75, 2],
        onSaveResumePosition: session._save,
        onSelectEpisode: (episode) =>
            session.open(session.units[episode.index]),
        recoveryService: PlaybackRecoveryService(maxRetries: 0),
      );
  final CatalogSession session;
  @override
  void startNextEpisodeCountdown({int seconds = 8}) {
    if (session.party ||
        !(currentUserSettings?.autoPlayNext ?? true) ||
        session.hidden)
      return;
    super.startNextEpisodeCountdown(
      seconds: (currentUserSettings?.autoPlayCountdown ?? seconds).clamp(1, 60),
    );
  }

  @override
  Future<void> seekTo(Duration target) async {
    if (!session.engine.ready || session.guest) return;
    await super.seekTo(target);
    if (session.engine.ready)
      session.publish?.call(snapshot.isPlaying, timeline.value.position);
  }

  @override
  Future<void> togglePlayPause() async {
    if (!session.engine.ready || session.guest) return;
    await super.togglePlayPause();
  }

  Future<void> follow(PartyClock target) async {
    if (!session.engine.ready ||
        session.hidden && !snapshot.isPip ||
        AudioSessionManager.instance.inCall)
      return;
    final playing =
        snapshot.isPlaying || snapshot.status == NovaPlaybackStatus.buffering;
    if (playing && !target.playing) await engine.pause();
    if ((target.position - snapshot.position).abs() >
        (target.playing
            ? const Duration(seconds: 2)
            : const Duration(milliseconds: 250)))
      await super.seekTo(target.position);
    if (!playing && target.playing && session.engine.ready)
      await super.togglePlayPause();
  }
}

class CatalogSession extends ChangeNotifier {
  CatalogSession({
    required this.item,
    required ContentUnit initial,
    required List<ContentUnit> episodes,
    required this.strings,
    CatalogEngine? playbackEngine,
    AudioLease? callLease,
    ContentRepository? repository,
    ContentDownloads? downloads,
    int? nextPage,
    this.season,
    this.sync,
    this.publish,
  }) : _callLease = callLease,
       engine = playbackEngine ?? CatalogEngine(callLease: callLease),
       _repository = repository ?? ContentRepository.instance,
       _downloads = downloads ?? ContentDownloads.instance,
       unit = initial {
    final seen = <String>{};
    units = [
      for (final entry in episodes)
        if (seen.add(entry.id) &&
            (entry.id == initial.id ||
                (!party || callLease != null) &&
                    entry.release?.isAfter(DateTime.now()) != true))
          entry,
    ];
    if (!units.any((entry) => entry.id == initial.id)) units.add(initial);
    if (!party && !offlineOnly) _nextPage = nextPage;
    controls = _Controls(this);
    captions = CatalogCaptions(engine, strings, item.id, _owner ?? 'guest');
    controls.recovery.state.addListener(_recoveryChanged);
    engine.snapshot.addListener(_tick);
    engine.tracks.addListener(_tracksChanged);
    sync?.addListener(_follow);
    _errors = engine.errors.listen((error) => _recover(error.code));
    _tracking.addListener(_ownerChanged);
  }

  void _ownerChanged() {
    if (_tracking.owner != _owner || _tracking.ready || _tracking.diskError) {
      _restoring?.complete();
      _restoring = null;
    }
    if (_disposed || _tracking.owner == _owner || failure == 'unauthenticated')
      return;
    _abort?.complete();
    _abort = null;
    _tracker?.dispose();
    _tracker = null;
    controls.cancelNextEpisodeCountdown();
    captions.clear();
    _fail('unauthenticated');
  }

  final ContentItem item;
  final AudioLease? _callLease;
  final ContentRepository _repository;
  final ContentDownloads _downloads;
  ContentUnit unit;
  late final List<ContentUnit> units;
  final AppLocalizations strings;
  final ValueListenable<PartyClock>? sync;
  final PartyPublisher? publish;
  final int? season;
  final CatalogEngine engine;
  late final CatalogCaptions captions;
  late final NovaPlayerController controls;
  final _tracking = ContentTracking.instance;
  final _owner = ContentTracking.instance.owner;
  int? _nextPage;
  bool _fetchingPage = false;
  bool get fetchingEpisodes => _fetchingPage;
  bool get hasMoreEpisodes => _nextPage != null;
  final _leave = Completer<void>();
  late final StreamSubscription<ContentFailure> _errors;
  WatchSessionTracker? _tracker;
  Completer<void>? _abort, _restoring;
  Timer? _partyHeartbeat;
  bool _disposed = false, _presence = false, _pip = false, _opened = false;
  bool loading = true, hidden = false;
  bool _offline = false, _following = false;
  String? failure;
  ContentSource? active;
  List<ContentSource> choices = const [];
  List<SkipInterval> _markers = const [];
  NovaSkipPrompt? _skipping;
  final _failed = <String>{};
  bool _refreshed = false;
  int _savedMs = 0, _lastProgressMs = 0;
  Duration _goodSince = Duration.zero;
  NovaPlaybackStatus _status = NovaPlaybackStatus.idle;
  String qualityId = 'auto';
  bool get guest => sync != null;
  bool get party => _callLease != null || sync != null || publish != null;
  bool get offlineOnly => item.data['offline'] == true;
  bool get isCurrent =>
      !_disposed && _tracking.owner == _owner && failure != 'unauthenticated';
  int get index => units.indexWhere((entry) => entry.id == unit.id);
  bool get _background =>
      hidden && !controls.snapshot.isPip && !engine.allowBackground;
  bool get _restricted =>
      failure == 'region' ||
      failure == 'rights' ||
      failure == 'permission-denied';
  bool get canRetry =>
      !_restricted &&
      failure != 'unauthenticated' &&
      failure != 'quota' &&
      failure != 'early';
  String get providerName => item.text('providerName').isNotEmpty
      ? item.text('providerName')
      : item.provider;
  String qualityLabel(ContentSource source) => source.height > 0
      ? '${source.height}p · ${source.format.toUpperCase()}'
      : adaptiveSource(source)
      ? '${strings.nsAuto} · ${source.format.toUpperCase()}'
      : source.label.isNotEmpty
      ? source.label
      : source.format.toUpperCase();
  String serverName(ContentSource source) => [
    if (_offline) strings.nvpOffline,
    source.provider == item.provider ? providerName : source.provider,
    if (source.label.isNotEmpty &&
        source.label != qualityLabel(source) &&
        source.label != '${source.height}p ${source.format.toUpperCase()}')
      source.label,
  ].join(' · ');

  Future<void> start() async {
    try {
      await captions.restore();
    } on Exception {
      if (isCurrent) AppNotification.warning(strings.nvpSaveFailed);
    }
    if (isCurrent && !party && _owner != null && !_tracking.ready &&
        !_tracking.diskError && (currentUserSettings?.resumePlayback ?? true)) {
      _restoring = Completer<void>();
      await _restoring!.future;
    }
    if (!isCurrent) return;
    if (_callLease != null) {
      await open(unit);
      return;
    }
    if (currentUserSettings?.playerOrientation == 'landscape') {
      unawaited(controls.setFullscreen(true));
    } else if (currentUserSettings?.playerOrientation == 'portrait') {
      unawaited(
        controls.orientationService.applyViewportMode(
          fullscreen: false,
          portraitShellAllowed: true,
        ),
      );
    }
    await open(unit);
  }

  Future<void> open(
    ContentUnit requested, {
    ContentSource? selected,
    bool refresh = false,
    bool recovering = false,
  }) async {
    if (!isCurrent || _abort != null || requested.id != unit.id && party)
      return;
    final previous = controls.snapshot;
    final changed = requested.id != unit.id;
    if (previous.isInitialized) _save(previous.position, previous.duration);
    if (changed || !_opened) {
      _tracker?.dispose();
      _tracker = null;
      _savedMs = 0;
      _lastProgressMs = 0;
      if (!party &&
          _tracking.enabled &&
          !_tracking.hidden(item.id) &&
          (currentUserSettings?.resumePlayback ?? true) &&
          !_tracking.completed(item.id, requested.id)) {
        _savedMs = _tracking.position(item.id, requested.id);
      }
    } else if (previous.isInitialized) {
      _savedMs = previous.position.inMilliseconds;
    }
    _opened = true;
    if (!recovering) {
      _failed.clear();
      _refreshed = false;
    }
    final resume =
        changed ||
        !previous.isInitialized ||
        previous.isPlaying ||
        previous.isBuffering;
    _skipping = null;
    final operation = _abort = Completer<void>();
    final callRevision = AudioSessionManager.instance.callRevision;
    final offlineSelected = selected != null && _offline;
    controls.cancelNextEpisodeCountdown();
    controls.cancelScrub();
    controls.recovery.reset();
    controls.skipPrompt.value = null;
    _markers = const [];
    _setPresence(false);
    _partyHeartbeat?.cancel();
    publish?.call(false, previous.position);
    loading = true;
    failure = null;
    active = null;
    choices = const [];
    _status = NovaPlaybackStatus.idle;
    unit = requested;
    captions.clear();
    notifyListeners();
    try {
      await engine.unload();
      if (!isCurrent) return;
      if (unit.release?.isAfter(DateTime.now()) == true)
        throw const ContentFailure('not-found');
      if (item.readable ||
          item.provider.isEmpty ||
          !item.id.startsWith('${item.provider}:') ||
          protectedMedia(item.data) ||
          protectedMedia(unit.data))
        throw const ContentFailure('rights');
      if (_callLease == null &&
          (!refresh || offlineOnly) && (selected == null || offlineSelected)) {
        final local = await _downloads.local(item.id, unit.id);
        if (!isCurrent) return;
        if (local != null && local.id == unit.id) {
          if (await _attempt(local, offline: true, selected: selected)) {
            if (isCurrent)
              await _begin(
                resume &&
                    callRevision == AudioSessionManager.instance.callRevision,
              );
            return;
          }
        }
      }
      if (offlineOnly) throw ContentFailure(failure ?? 'offline');
      _offline = false;
      var resolve =
          refresh ||
          requested.sources.isEmpty ||
          requested.sources.every(
            (s) => s.expired || s.url.startsWith('file:'),
          );
      if (requested.sources.isEmpty &&
          item.kind == ContentKind.movie &&
          item.sources.isNotEmpty &&
          !refresh) {
        unit = ContentUnit.fromMap({
          ...requested.data,
          'sources': [for (final source in item.sources) source.data],
        });
        resolve = false;
      }
      while (isCurrent) {
        if (resolve) {
          final result = await _repository.resolve(
            item.id,
            requested.id,
            refresh: refresh,
            abortTrigger: operation.future,
          );
          if (!isCurrent) return;
          if (result.id != requested.id) throw const ContentFailure('invalid');
          final attributes = {...requested.data}
            ..remove('sources')
            ..remove('expiresAt')
            ..remove('offlineExpiresAt');
          unit = ContentUnit.fromMap({...attributes, ...result.data});
        }
        if (await _attempt(unit, offline: false, selected: selected)) {
          if (!isCurrent) return;
          try {
            await _begin(
              resume &&
                  callRevision == AudioSessionManager.instance.callRevision,
            );
            return;
          } on ContentFailure catch (error) {
            if (error.code != 'expired' || !isCurrent) rethrow;
            failure = error.code;
            await engine.unload();
          }
        }
        if (_refreshed ||
            refresh ||
            !isCurrent ||
            _restricted ||
            resolve && unit.sources.isEmpty)
          break;
        _refreshed = true;
        refresh = resolve = true;
        _failed.clear();
      }
      if (isCurrent) _fail(failure ?? 'unavailable');
    } on ContentFailure catch (error) {
      if (isCurrent) _fail(error.code);
    } on TimeoutException {
      if (isCurrent) _fail('deadline-exceeded');
    } on IOException {
      if (isCurrent) _fail('unavailable');
    } on PlatformException {
      if (isCurrent) _fail('format');
    } finally {
      if (identical(_abort, operation)) _abort = null;
      final pending = _pendingRecovery;
      _pendingRecovery = null;
      if (pending != null && isCurrent && failure == null)
        unawaited(_recover(pending));
    }
  }

  Future<bool> _attempt(
    ContentUnit candidate, {
    required bool offline,
    ContentSource? selected,
  }) async {
    _offline = offline;
    if (protectedMedia(candidate.data) ||
        candidate.provider.isNotEmpty && candidate.provider != item.provider ||
        candidate.release?.isAfter(DateTime.now()) == true) {
      failure = 'rights';
      return false;
    }
    final deadline = candidate.expiresAt;
    if (deadline?.isAfter(DateTime.now()) == false ||
        candidate.data['expiresAt'] != null && deadline == null) {
      failure = 'expired';
      return false;
    }
    final sources = deadline == null
        ? candidate.sources
        : [
            for (final source in candidate.sources)
              if (source.expiresAt == null &&
                      source.data['expiresAt'] == null ||
                  source.expiresAt?.isAfter(deadline) == true)
                ContentSource.fromMap({
                  ...source.data,
                  'expiresAt': deadline.toIso8601String(),
                })
              else
                source,
          ];
    choices = orderSources(
      [
        for (final source in sources)
          if (source.provider == item.provider) source,
      ],
      offline: offline,
      selected: selected?.url,
      preferredHeight: engine.preferredHeight,
    );
    if (choices.isEmpty && candidate.sources.isNotEmpty) {
      failure =
          sourceRejection(candidate.sources.first, offline: offline) ??
          'rights';
    }
    for (final source in choices) {
      if (!isCurrent || _failed.contains(source.url)) continue;
      active = source;
      failure = null;
      final descriptor = NovaMediaSource(
        url: source.url,
        offline: offline,
        title: item.title,
        subtitle: candidate.title,
        episodeIndex: index,
        episodeNumber: candidate.number,
        totalEpisodes: units.length,
        qualityLabel: qualityLabel(source),
        serverLabel: serverName(source),
      );
      controls.updateCatalog(
        source: descriptor,
        servers: [
          for (final row in choices)
            NovaServerOption(
              id: row.id,
              name: serverName(row),
              provider: row.provider,
              quality: qualityLabel(row),
              isSelected: row == source,
            ),
        ],
      );
      notifyListeners();
      try {
        await engine.prepare(source, descriptor);
      } on ContentFailure catch (e) {
        failure = e.code;
      } on TimeoutException {
        failure = 'deadline-exceeded';
      } on Exception {
        failure = 'unavailable';
      }
      if (!isCurrent) return false;
      if (failure != null) {
        _failed.add(source.url);
        await engine.unload();
        if (!isCurrent) return false;
        if (_restricted) return false;
        if (choices.any((s) => !_failed.contains(s.url))) {
          AppNotification.info(strings.watchPlaybackFailed);
        }
        continue;
      }
      unit = candidate;
      return true;
    }
    return false;
  }

  String _denial(WatchSessionStart access) => switch (access) {
    WatchSessionStart.earlyAccessRequired => 'early',
    WatchSessionStart.quotaExhausted || WatchSessionStart.deviceQuotaExhausted => 'quota',
    WatchSessionStart.standingRestricted => 'standing_restricted',
    WatchSessionStart.standingUnavailable => 'standing_unavailable',
    _ => 'access',
  };

  void _standingDenied(WatchSessionStart access) {
    if (!isCurrent) return;
    _tracker = null;
    controls.cancelNextEpisodeCountdown();
    _save(controls.snapshot.position, controls.snapshot.duration);
    _fail(_denial(access));
  }

  Future<void> _begin(bool resume) async {
    final duration = engine.duration;
    final rejection = sourceRejection(active!, offline: _offline);
    if (rejection != null) throw ContentFailure(rejection);
    if (!_offline && _tracker == null) {
      final tracker = WatchSessionTracker(
        onStandingDenied: _standingDenied,
        contentId: item.id,
        contentKind: switch (item.kind) {
          ContentKind.donghua || ContentKind.anime => 'anime',
          _ => 'movie',
        },
        episodeIndex: item.kind == ContentKind.movie ? 0 : index,
        totalDurationMs: duration.inMilliseconds,
      );
      final access = await tracker.startServerSession();
      if (access != WatchSessionStart.started || !isCurrent) {
        tracker.dispose();
        throw ContentFailure(_denial(access));
      }
      _tracker = tracker;
    }
    final position = resumePosition(
      sync?.value.position.inMilliseconds ?? _savedMs,
      duration,
      completed: false,
    );
    _lastProgressMs = position.inMilliseconds;
    _goodSince = position;
    _tracker?.onProgressUpdate(
      positionMs: position.inMilliseconds,
      isPlaying: false,
      speed: 1,
    );
    _markers = [
      ?SkipInterval.parse(
        unit.data['intro'],
        duration,
        NovaSkipKind.intro,
        strings.nvpIntro,
      ),
      ?SkipInterval.parse(
        unit.data['outro'],
        duration,
        NovaSkipKind.outro,
        strings.nvpOutro,
      ),
    ];
    await engine.authorize(position);
    if (!isCurrent) return;
    qualityId = 'auto';
    _setEpisodes();
    failure = null;
    loading = false;
     captions.configure(active!, offline: _offline, unitId: unit.id);
    if (index + 1 == units.length) unawaited(loadMoreEpisodes());
    controls.showControls();
    notifyListeners();
    if (guest) {
      _follow();
    } else if (_callLease == null && resume && !_background && !AudioSessionManager.instance.inCall) {
      await controls.togglePlayPause();
    }
    if (!isCurrent) return;
    if (publish != null) {
      _partyHeartbeat = Timer.periodic(
        const Duration(seconds: 5),
        (_) =>
            publish!(controls.snapshot.isPlaying, controls.snapshot.position),
      );
    }
  }

  void _setEpisodes() {
    controls.updateCatalog(
      source: controls.source.copyWith(
        episodeIndex: index,
        totalEpisodes: units.length,
      ),
      episodes: [
        for (final (i, entry) in units.indexed)
          NovaEpisodeItem(
            index: i,
            number: entry.number,
            title: entry.title,
            isCurrent: entry.id == unit.id,
            isWatched: _tracking.completed(item.id, entry.id),
          ),
      ],
    );
  }

  Future<void> loadMoreEpisodes() async {
    if (!hasMoreEpisodes || _fetchingPage || !isCurrent) return;
    _fetchingPage = true;
    notifyListeners();
    final ids = units.map((entry) => entry.id).toSet();
    final scannedIds = <String>{};
    var repeatedPages = 0;
    try {
      // An embedded preview can overlap whole pages. Only stop prefetch when
      // the provider repeatedly returns no new rows; retain the manual cursor.
      while (_nextPage != null) {
        final page = _nextPage!;
        final result = await _repository.units(
          item.id,
          page: page,
          season: season,
          abortTrigger: _leave.future,
        );
        if (!isCurrent) return;
        _nextPage = result.more && page < 10000 ? page + 1 : null;
        final additions = <ContentUnit>[];
        final scanned = scannedIds.length;
        for (final entry in result.items) {
          scannedIds.add(entry.id);
          if ((season == null || entry.seasonOrder == season) &&
              playableEpisode(item, entry) &&
              ids.add(entry.id)) {
            additions.add(entry);
          }
        }
        if (scannedIds.length != scanned) repeatedPages = 0;
        if (additions.isEmpty) {
          if (scannedIds.length == scanned && ++repeatedPages >= 3) break;
          continue;
        }
        final ordered = selectUnits([...units, ...additions]);
        units
          ..clear()
          ..addAll(ordered);
        if (!loading && failure == null) {
          _setEpisodes();
          if (controls.snapshot.status == NovaPlaybackStatus.completed &&
              controls.hasNextEpisode &&
              !controls.nextEpisode.value.visible) {
            controls.startNextEpisodeCountdown();
          }
        }
        if (index + 1 < units.length) break;
      }
    } on ContentFailure {
      if (isCurrent) {
        AppNotification.warning(
          strings.nvpMaintenance,
          actionLabel: strings.retry,
          onAction: loadMoreEpisodes,
        );
      }
    } finally {
      _fetchingPage = false;
      if (isCurrent) notifyListeners();
    }
  }

  void _fail(String code) {
    _setPresence(false);
    _partyHeartbeat?.cancel();
    publish?.call(false, controls.snapshot.position);
    loading = false;
    failure = code;
    unawaited(engine.unload());
    unawaited(controls.finishPlayback());
    notifyListeners();
  }

  void _tracksChanged() {
    if (!loading && engine.ready) {
      captions.updateTracks();
      notifyListeners();
    }
  }

  void _recoveryChanged() {
    if (controls.recovery.state.value.hasFatalError)
      unawaited(_recover('deadline-exceeded'));
  }

  String? _pendingRecovery;

  Future<void> _recover(String code) async {
    if (!isCurrent || active == null || failure != null) return;
    if (_abort != null) {
      _pendingRecovery = code;
      return;
    }
    if (loading) return;
    if (code == 'region' || code == 'rights' || code == 'permission-denied') {
      _save(controls.snapshot.position, controls.snapshot.duration);
      _fail(code);
      return;
    }
    _failed.add(active!.url);
    final alternative = choices
        .where((s) => !_failed.contains(s.url) && !s.expired)
        .firstOrNull;
    if (alternative != null) {
      AppNotification.info(
        strings.watchSwitchedToServer(serverName(alternative)),
      );
      await open(unit, selected: alternative, recovering: true);
    } else if (!_refreshed && !offlineOnly) {
      _refreshed = true;
      _failed.clear();
      await open(unit, refresh: true, recovering: true);
    } else {
      _save(controls.snapshot.position, controls.snapshot.duration);
      _fail(code);
    }
  }

  void _save(Duration position, Duration duration) {
    if (!isCurrent ||
        loading ||
        duration <= Duration.zero ||
        position <= Duration.zero ||
        !controls.snapshot.isInitialized)
      return;
    final ms = position.inMilliseconds.clamp(0, duration.inMilliseconds);
    if (ms == _savedMs) return;
    _savedMs = ms;
    unawaited(
      _tracking.progress(
        item,
        unit,
        position: ms,
        total: duration.inMilliseconds,
      ),
    );
  }

  void _setPresence(bool playing) {
    if (_presence == playing || !isCurrent) return;
    _presence = playing;
    _tracking.presence(item, active: playing);
  }

  void _tick() {
    final snap = controls.snapshot;
    if (_pip != snap.isPip) {
      _pip = snap.isPip;
      if (_pip) controls.cancelNextEpisodeCountdown();
      engine.viewport.hidden = hidden && !_pip;
      if (!_pip && hidden) unawaited(lifecycle(AppLifecycleState.paused));
      if (_pip && hidden)
        unawaited(controls.handleLifecycleState(AppLifecycleState.resumed));
      notifyListeners();
    }
    if (loading || !engine.ready || !snap.isInitialized) return;
    final changed = snap.status != _status;
    if (changed) {
      _status = snap.status;
      _setPresence(snap.isPlaying);
      publish?.call(snap.isPlaying, snap.position);
      if (snap.status == NovaPlaybackStatus.paused ||
          snap.status == NovaPlaybackStatus.completed)
        _save(snap.position, snap.duration);
      if (!snap.isPlaying) _goodSince = snap.position;
    }
    final ms = snap.position.inMilliseconds;
    if (_lastProgressMs == ms && !changed) return;
    final tracker = _tracker;
    if (tracker != null && !_offline && !tracker.isCompleted) {
      final jumped = (ms - _lastProgressMs).abs() > 2000 * snap.speed;
      tracker.onProgressUpdate(
        positionMs: ms,
        isPlaying: snap.isPlaying && !jumped,
        speed: snap.speed,
      );
      if (tracker.isLocallyEligible()) {
        unawaited(tracker.completeSession(finalPositionMs: ms, speed: snap.speed));
      }
    }
    _lastProgressMs = ms;
    if (snap.isPlaying &&
        snap.position - _goodSince >= const Duration(seconds: 30)) {
      _refreshed = false;
      _failed.clear();
      _goodSince = snap.position;
    }
    NovaSkipPrompt? prompt;
    if (!guest) {
      for (final marker in _markers) {
        if (marker.contains(snap.position)) {
          prompt = marker.prompt;
          break;
        }
      }
    }
    if (controls.skipPrompt.value != prompt) controls.skipPrompt.value = prompt;
    if (_callLease == null &&
        prompt != null &&
        snap.isPlaying &&
        prompt.targetPosition < snap.duration &&
        currentUserSettings?.autoOpEdSkip == true &&
        _skipping != prompt) {
      _skipping = prompt;
      unawaited(controls.executeSkipPrompt());
    } else if (prompt == null) {
      _skipping = null;
    }
  }

  void _follow() async {
    if (_following || !engine.ready || sync == null) return;
    _following = true;
    try {
      PartyClock next;
      do {
        next = sync!.value;
        await (controls as _Controls).follow(next);
      } while (engine.ready && next != sync!.value);
    } finally {
      _following = false;
    }
  }

  Future<void> lifecycle(AppLifecycleState state) async {
    if (_disposed) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      hidden = true;
      engine.viewport.hidden = !controls.snapshot.isPip;
      controls.cancelNextEpisodeCountdown();
      if (engine.allowBackground && !party) {
        _save(controls.snapshot.position, controls.snapshot.duration);
        await controls.orientationService.setWakelock(false);
        return;
      }
    } else if (state == AppLifecycleState.resumed) {
      hidden = false;
      engine.viewport.hidden = false;
    }
    await controls.handleLifecycleState(state);
    if (state == AppLifecycleState.resumed && isCurrent) {
      if (guest) _follow();
      if (controls.snapshot.isPlaying)
        await controls.orientationService.setWakelock(true);
    }
  }

  @override
  void dispose() {
    _save(controls.snapshot.position, controls.snapshot.duration);
    _setPresence(false);
    _disposed = true;
    _partyHeartbeat?.cancel();
    _abort?.complete();
    _restoring?.complete();
    _leave.complete();
    sync?.removeListener(_follow);
    _tracking.removeListener(_ownerChanged);
    unawaited(_errors.cancel());
    _tracker?.dispose();
    engine.snapshot.removeListener(_tick);
    engine.tracks.removeListener(_tracksChanged);
    controls.recovery.state.removeListener(_recoveryChanged);
    captions.dispose();
    controls.dispose();
    unawaited(engine.dispose());
    super.dispose();
  }
}
