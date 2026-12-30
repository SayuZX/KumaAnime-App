import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import 'models.dart';
import 'repository.dart';

class StandingController extends ChangeNotifier with WidgetsBindingObserver {
  StandingController(this.repository, {this.targetUid}) : queue = false;
  StandingController.queue(this.repository) : targetUid = null, queue = true;

  final StandingRepository repository;
  final String? targetUid;
  final bool queue;
  StandingSnapshot? _standing;
  List<StandingViolation>? _appeals;
  StreamSubscription<void>? _subscription;
  Timer? _timer;
  bool _disposed = false;
  bool _paused = false;
  bool _signedOut = false;
  bool _again = false;
  bool loading = false;
  bool saving = false;
  Exception? error;
  Exception? submissionError;

  bool get current => !_disposed && !_signedOut && repository.current();
  StandingSnapshot? get standing => current ? _standing : null;
  List<StandingViolation>? get appeals => current ? _appeals : null;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      refresh();
    } else if (state == AppLifecycleState.paused) {
      _paused = true;
      _timer?.cancel();
    }
  }

  void _observe() {
    _subscription ??= repository.changes().listen(
      (_) => refresh(),
      onError: (Object _) {
        if (!current || !loading) refresh();
      },
      onDone: () {
        _subscription = null;
        if (!current && !_disposed) refresh();
      },
    );
  }

  Future<void> refresh() async {
    if (_disposed) return;
    if (!current) {
      _signedOut = true;
      _timer?.cancel();
      unawaited(_subscription?.cancel());
      _subscription = null;
      _standing = null;
      _appeals = null;
      error = const NovaMemberException('unauthenticated', 'account_changed');
      notifyListeners();
      return;
    }
    if (_paused) return;
    if (loading || saving) {
      _again = true;
      return;
    }
    _observe();
    _timer?.cancel();
    loading = true;
    error = null;
    notifyListeners();
    do {
      _again = false;
      try {
        if (queue) {
          _appeals = await repository.queue();
        } else {
          _standing = await repository.fetch(targetUid: targetUid);
        }
        error = null;
      } on Exception catch (failure) {
        _standing = null;
        _appeals = null;
        error = failure;
      }
    } while (current && !_paused && _again);
    loading = false;
    if (_disposed) return;
    if (current && !_paused && error == null) {
      // Polling also covers a missed live event, and changes to another user's
      // private record while an administrator has its detail page open.
      var delay = queue || targetUid != null
          ? const Duration(seconds: 45)
          : const Duration(minutes: 3);
      final state = _standing;
      final expires = state?.nextExpiry;
      if (expires != null) {
        final remaining = expires.difference(state!.serverTime);
        if (remaining < delay) delay = remaining;
      }
      _timer = Timer(delay, refresh);
    }
    notifyListeners();
  }

  Future<bool> submit(Future<void> Function() action) async {
    if (!current || loading || saving) return false;
    saving = true;
    submissionError = null;
    notifyListeners();
    try {
      await action();
    } on Exception catch (failure) {
      submissionError = failure;
    } finally {
      saving = false;
    }
    // A timed-out write may already have been committed. Reconcile before
    // offering a retry, without discarding the user's draft on a failed read.
    final accepted = submissionError == null;
    await refresh();
    return accepted && current;
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
