import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/seasonal/models/seasonal_calendar.dart';

import '../data/badge_decoder.dart';
import '../data/badge_registry.dart';
import '../domain/badge_models.dart';
import '../repositories/badge_repository.dart';
import '../services/badge_rows.dart';

class BadgeController extends ChangeNotifier with WidgetsBindingObserver {
  BadgeController({BadgeRepository? repository, BadgeRegistry? registry})
    : _repository = repository ?? const BadgeRepository(),
      _registry = registry ?? BadgeRegistry.instance {
    _rows = BadgeRows(_repository, _registry);
  }

  static final instance = BadgeController();
  static const _changed = NovaMemberException('unauthenticated', 'account_changed');
  static const _invalid = NovaMemberException('internal', 'invalid_badge_state');
  static const _invalidSelection = NovaMemberException('invalid-argument', 'invalid_badges');
  static const _defaults = [0, 500, 1500, 3500, 7500, 15000, 30000, 60000, 100000, 200000];

  final BadgeRepository _repository;
  final BadgeRegistry _registry;
  late final BadgeRows _rows;
  final _elapsed = Stopwatch();
  StreamSubscription<String?>? _auth;
  StreamSubscription<Object?>? _revisions;
  StreamSubscription<bool>? _connectivity;
  final _clockRevision = ValueNotifier(0);
  ValueListenable<int> get clockRevision => _clockRevision;
  SeasonalCalendar? _calendar;
  SeasonalCalendar get calendar => _calendar ?? SeasonalCalendar.bundled;
  List<BadgeEntry>? _inventory;
  Timer? _revisionTimer, _boundary;
  int _generation = 0;
  bool _active = true, _disposed = false;
  bool _loading = false;
  String? _owner, _error;
  BadgeSnapshot? _snapshot;
  Future<void> _tail = Future.value();
  Future<void>? _refresh;

  String? get owner => _owner;
  String? get error => _error;
  bool get loading => _loading;
  List<BadgeEntry> get inventory {
    final state = _snapshot;
    if (state == null) return const [];
    return _inventory ??= List.unmodifiable([
      for (final entry in state.byId.values) if (entry.group != 'event') entry,
      for (final design in _registry.designs) state.byId[design.id] ?? design,
    ]);
  }
  List<String> get equipped => _snapshot?.equipped ?? const [];
  List<String> get fresh => _snapshot?.fresh ?? const [];
  List<BadgeEvent> get events => _snapshot?.events ?? const [];
  List<BadgeEvent> get missions => _snapshot?.missions ?? const [];
  int get xp => _snapshot?.xp ?? 0;
  int get rank => _snapshot?.rank ?? 0;
  int get seasonXp => _snapshot?.seasonXp ?? 0;
  int get level => _snapshot?.level ?? 0;
  int get streak => _snapshot?.streak ?? 0;
  int get seasonEnd => _snapshot?.seasonEnd ?? 0;
  int get seasonRank => _snapshot?.seasonRank ?? 0;
  double get multiplier => _snapshot?.multiplier ?? 1;
  int get dailyXpLimit => _snapshot?.dailyXpLimit ?? 0;
  List<int> get thresholds => _snapshot?.thresholds ?? _defaults;
  List<BadgeRankHistory> get history => _snapshot?.history ?? const [];
  List<BadgeRankHistory> get seasonHistory => _snapshot?.seasonHistory ?? const [];
  int get now => _snapshot == null
      ? DateTime.now().millisecondsSinceEpoch
      : _snapshot!.now + _elapsed.elapsedMilliseconds;

  BadgeEntry? entry(String id) =>
      _snapshot?.byId[BadgeRegistry.canonicalId(id)] ?? _registry.byId(id);

  void calendarChanged(SeasonalCalendar calendar, String day) {
    final previous = _calendar;
    _calendar = calendar;
    _registry.setCalendar(calendar, day);
    _inventory = null;
    if (_owner == null || _disposed) return;
    final state = _snapshot;
    if (state != null && identical(previous, calendar) &&
        calendar.dateKey(DateTime.fromMillisecondsSinceEpoch(state.now, isUtc: true)) == day) return;
    // A request begun before midnight may still be in flight. Re-check after it
    // settles instead of accepting yesterday's response as today's check-in.
    final generation = _generation;
    final pending = _refresh;
    scheduleMicrotask(() async {
      if (pending != null) await pending;
      if (_generation != generation || !_active || _calendar != calendar) return;
      final missing = calendar.onDate(day).any((event) => entry(event.id)?.owned != true);
      if (missing) {
        await refresh();
      } else {
        notifyListeners();
      }
    });
  }

  ValueListenable<List<String>> watchRow(String uid) => _rows.watchRow(uid);
  List<String> row(String uid) => watchRow(uid).value;

  void start() {
    if (_auth != null || _disposed) return;
    final binding = WidgetsBinding.instance;
    _active = binding.lifecycleState == null || binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
    _registry.addListener(_rows.invalidate);
    if (!_registry.ready) {
      unawaited(_registry.load().onError<Exception>((failure, stack) {
        if (!_disposed) {
          _error = 'invalid_badge_catalog';
          notifyListeners();
        }
      }));
    }
    _auth = _repository.sessions().listen(
      _switchAccount,
      onError: (Object failure) => _switchAccount(null),
    );
  }

  void _switchAccount(String? uid) {
    if (_disposed || _owner == uid) return;
    final generation = ++_generation;
    _stopListening();
    _owner = uid;
    _snapshot = null;
    _inventory = null;
    _clockRevision.value++;
    _error = null;
    _loading = uid != null && _active;
    _refresh = null;
    _tail = Future.value();
    _rows.bind(null);
    _registry.clearExtras();
    notifyListeners();
    if (uid != null) unawaited(_restore(uid, generation));
  }

  Future<void> _restore(String uid, int generation) async {
    try {
      if (!_registry.ready) await _registry.load();
      if (generation != _generation || _snapshot != null) return;
      _rows.bind(uid);
      final cached = _repository.cached(uid);
      if (cached != null) {
        try {
          _set(decodeBadges(_registry, uid, cached, cached: true));
          notifyListeners();
        } on FormatException {
          unawaited(_repository.store(uid, null));
        }
      }
    } on Exception {
      if (generation != _generation) return;
    }
    if (_active && generation == _generation) unawaited(refresh());
  }

  void _listen(String uid) {
    if (_revisions != null) return;
    _revisions = _repository.revisions(uid).listen(
      (_) {
        _revisionTimer ??= Timer(const Duration(milliseconds: 500), () {
          _revisionTimer = null;
          if (_refresh == null) {
            unawaited(refresh());
          } else {
            final generation = _generation;
            _refresh!.then((_) {
              if (generation == _generation && _active) unawaited(refresh());
            });
          }
        });
      },
      onError: (Object failure) => _revisions = null,
      cancelOnError: true,
    );
  }

  void _stopListening() {
    _connectivity?.cancel();
    _connectivity = null;
    _revisionTimer?.cancel();
    _revisionTimer = null;
    _boundary?.cancel();
    _revisions?.cancel();
    _revisions = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_active == active) return;
    _active = active;
    _rows.setActive(active);
    if (active) {
      unawaited(refresh());
    } else {
      _stopListening();
    }
  }

  void _set(BadgeSnapshot next) {
    _snapshot = next;
    _inventory = null;
    _elapsed..reset()..start();
    _clockRevision.value++;
    final instant = DateTime.fromMillisecondsSinceEpoch(next.now, isUtc: true);
    _registry.setCalendar(calendar, calendar.dateKey(instant));
    _rows.bind(next.uid);
    _rows.updateSelf(next.equipped);
    _boundary?.cancel();
    if (!_active) return;
    int? earliest;
    void consider(int at) {
      if (at > next.now && (earliest == null || at < earliest!)) earliest = at;
    }
    for (final item in next.events.followedBy(next.missions)) {
      consider(item.start);
      consider(item.end);
    }
    if (earliest != null) {
      _boundary = Timer(Duration(milliseconds: earliest! - next.now + 250), refresh);
    }
  }

  Future<void> refresh() {
    final uid = _owner;
    if (uid == null || !_active || _disposed) return Future.value();
    _listen(uid);
    final generation = _generation;
    return _refresh ??= _enqueue('badges', const {}).whenComplete(() {
      if (generation == _generation) _refresh = null;
    });
  }

  Future<void> equip(List<String> ids) async {
    final selection = ids.map(BadgeRegistry.canonicalId).toList(growable: false);
    if (selection.length > BadgeRegistry.maxFeaturedBadges ||
        selection.toSet().length != selection.length ||
        selection.any((id) => _snapshot?.byId[id]?.owned != true)) {
      throw _invalidSelection;
    }
    await _enqueue('equipBadges', {'equipped': selection});
  }

  Future<void> claim(String key) => _enqueue('claimBadgeEvent', {'key': key});

  Future<void> acknowledge(List<String> ids) async {
    final seen = ids.map(BadgeRegistry.canonicalId).toSet();
    if (seen.isEmpty) return;
    await _enqueue('ackBadges', {'ids': seen.toList(growable: false)});
  }

  // Reads, writes and acknowledgment responses are full snapshots. Serialize
  // them per session so an older GET cannot overwrite a committed edit.
  Future<void> _enqueue(String action, Map<String, dynamic> payload) {
    final uid = _owner;
    if (uid == null || _disposed) return Future.error(_changed);
    final generation = _generation;
    final pending = _tail.then((_) async {
      final read = action == 'badges';
      if (generation != _generation) {
        if (!read) throw _changed;
        return;
      }
      _loading = true;
      _error = null;
      notifyListeners();
      try {
        if (!_registry.ready) await _registry.load();
        if (generation != _generation) throw _changed;
        final data = await _repository.request(uid, action, payload);
        if (generation != _generation) throw _changed;
        _set(decodeBadges(_registry, uid, data));
        _connectivity?.cancel();
        _connectivity = null;
        unawaited(_repository.store(uid, data));
      } on Exception catch (failure) {
        final problem = failure is NovaMemberException ? failure : _invalid;
        if (generation == _generation) {
          _error = problem.code;
          if (_active && const {'unavailable', 'deadline-exceeded'}.contains(problem.code)) {
            _connectivity ??= _repository.connectivity().listen((online) {
              if (online && generation == _generation && _active) unawaited(refresh());
            }, onError: (Object _) => _connectivity = null, cancelOnError: true);
          }
          if (problem.code == 'unauthenticated' ||
              (read && const {'permission-denied', 'not-found'}.contains(problem.code))) {
            _snapshot = null;
            _inventory = null;
            _clockRevision.value++;
            _boundary?.cancel();
            _rows.bind(null);
            _registry.clearExtras();
            unawaited(_repository.store(uid, null));
          }
        }
        if (!read) throw problem;
      } finally {
        if (generation == _generation) {
          _loading = false;
          notifyListeners();
        }
      }
    });
    _tail = pending.onError<NovaMemberException>((_, _) {});
    return pending;
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _stopListening();
    _auth?.cancel();
    _registry.removeListener(_rows.invalidate);
    _rows.dispose();
    _clockRevision.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
