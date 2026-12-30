import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import 'progress_state.dart';
import 'progression_repository.dart';

class ProgressionController extends ChangeNotifier with WidgetsBindingObserver {
  ProgressionController(this.repository, {String? subject})
    : uid = subject ?? repository.owner;

  final ProgressionRepository repository;
  final String uid;
  bool get self => uid == repository.owner;
  ProgressState? state;
  Object? error;
  final older = <RewardClaim>[];
  Object? historyError;
  bool loadingHistory = false;
  bool hasMore = false;
  bool busy = false;
  bool _disposed = false, _dirty = false, _active = true;
  Timer? _reset;
  StreamSubscription<Object?>? _watch;

  bool get denied =>
      error is NovaMemberException &&
      switch ((error as NovaMemberException).code) {
        'permission-denied' || 'unauthenticated' || 'not-found' => true,
        _ => false,
      };

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _listen();
    unawaited(refresh());
  }

  void _listen() {
    if (!_active || _watch != null) return;
    final changes = self
        ? repository.revisions()
        : repository.profileRevisions();
    _watch = changes.listen(
      (_) => refresh(),
      onError: (Object failure) {
        if (_disposed) return;
        _watch = null;
        _fail(failure);
        notifyListeners();
      },
      cancelOnError: true,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    final active = lifecycle == AppLifecycleState.resumed;
    if (_active == active) return;
    _active = active;
    if (active) {
      refresh();
    } else {
      _watch?.cancel();
      _watch = null;
      _reset?.cancel();
    }
  }

  Future<void> refresh() async {
    if (_disposed || !_active) return;
    if (busy) {
      _dirty = true;
      return;
    }
    _listen();
    await _run(() => repository.load(uid: uid));
  }

  Future<bool> claim(ProgressItem item) async {
    if (!self || state?.itemByKey(item.key)?.claimable != true) return false;
    return _run(() => repository.claim(item.key));
  }

  Future<bool> showcase(List<String> ids, String privacy) async {
    if (!self ||
        ids.length > ProgressState.maxPins ||
        ids.toSet().length != ids.length ||
        ids.any((id) => state?.achievement(id)?.completed != true) ||
        !ProgressState.visibility.contains(privacy))
      return false;
    return _run(() => repository.showcase(ids, privacy));
  }

  Future<void> loadMore() async {
    final first = state?.rewards.claims;
    if (_disposed ||
        !self ||
        busy ||
        loadingHistory ||
        !hasMore ||
        first == null)
      return;
    final cursor = older.isEmpty ? first.last : older.last;
    loadingHistory = true;
    historyError = null;
    notifyListeners();
    try {
      final page = await repository.history(cursor);
      if (_disposed ||
          state?.rewards.claims.firstOrNull?.key != first.first.key)
        return;
      older.addAll(page.claims);
      hasMore = page.more;
    } on Exception catch (failure) {
      if (_disposed) return;
      if (failure is NovaMemberException &&
          const {
            'permission-denied',
            'unauthenticated',
          }.contains(failure.code)) {
        _fail(failure);
      } else {
        historyError = failure;
      }
    } finally {
      if (!_disposed) {
        loadingHistory = false;
        notifyListeners();
      }
    }
  }

  void _fail(Object failure) {
    error = failure;
    if (denied || !self) {
      state = null;
      older.clear();
      hasMore = false;
      _reset?.cancel();
    }
  }

  Future<bool> _run(Future<ProgressState> Function() request) async {
    if (_disposed || busy || !_active) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final next = await request();
      if (_disposed) return false;
      if (state == null ||
          next.rewards.claims.firstOrNull?.key !=
              state!.rewards.claims.firstOrNull?.key) {
        older.clear();
        hasMore = next.rewards.more;
        historyError = null;
      }
      state = next;
      _reset?.cancel();
      if (_active) {
        _reset = Timer(
          next.clock.until(next.resetAt) + const Duration(milliseconds: 250),
          refresh,
        );
      }
      return true;
    } on Exception catch (failure) {
      if (!_disposed) _fail(failure);
      return false;
    } finally {
      if (!_disposed) {
        busy = false;
        notifyListeners();
        if (_dirty) {
          _dirty = false;
          unawaited(refresh());
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _reset?.cancel();
    _watch?.cancel();
    super.dispose();
  }
}
