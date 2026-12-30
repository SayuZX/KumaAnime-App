import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/paymentRepository.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';

enum InvoiceAction { check, cancel, regenerate, restore }

/// Owns one invoice at a time. Responses to an old watch or mutation must
/// never replace a newer receipt, or reveal the prior account's instructions.
class PaymentController extends ChangeNotifier {
  PaymentController(this.repository, this._id, {required this.allowPayment}) {
    _account = repository.service.accountChanges.listen(
      (_) => _clear(),
      onError: _clear,
    );
    _listen();
  }

  final PaymentRepository repository;
  final bool allowPayment;
  String _id;
  late final StreamSubscription<void> _account;
  StreamSubscription<InvoiceState>? _watch;
  Timer? _cooldown;
  Timer? _deadline;
  int _revision = 0;
  bool _disposed = false;
  bool _paused = false;
  bool _elapsed = false;
  bool _restored = false;
  bool signedOut = false;
  InvoiceState? snapshot;
  Object? error;
  InvoiceAction? action;

  bool get active => !_disposed && !signedOut;
  bool get busy => action != null;
  bool get canCheck => active && !busy && _cooldown == null && !_paused;
  bool get actionable => allowPayment && snapshot?.transaction.isQris == true;
  bool get canCancel =>
      actionable &&
      !busy &&
      !_paused &&
      !_elapsed &&
      error == null &&
      snapshot?.transaction.status == PaymentStatus.pending &&
      snapshot?.transaction.issue != 'payment_unverified';
  bool canSave(String qr) =>
      canShowCode && !_elapsed && snapshot?.transaction.qrString == qr;
  bool get canShowCode =>
      actionable &&
      error == null &&
      !_paused &&
      action != InvoiceAction.cancel &&
      snapshot?.transaction.status == PaymentStatus.pending;

  void _stop() {
    _revision++;
    _deadline?.cancel();
    unawaited(_watch?.cancel());
    _watch = null;
  }

  void _clear([Object? failure]) {
    if (_disposed) return;
    _stop();
    signedOut = true;
    snapshot = null;
    action = null;
    error = failure;
    notifyListeners();
  }

  void _failed(Object failure) {
    if (!active) return;
    if (accountUnavailable(failure)) return _clear(failure);
    _deadline?.cancel();
    action = null;
    error = failure;
    if (failure is MonetizationException && failure.code == 'not-found')
      snapshot = null;
    notifyListeners();
  }

  void _accept(InvoiceState next) {
    if (!active) return;
    final tx = next.transaction;
    if (tx.id != _id) {
      _failed(const MonetizationException('internal', 'invalid_transaction'));
      return;
    }
    _deadline?.cancel();
    snapshot = next;
    final until = tx.expiresAt;
    _elapsed =
        until != null && until.difference(next.serverTime) <= next.transit;
    action = null;
    error = null;
    if (tx.status.terminal && !tx.needsAccessSync) {
      _cooldown?.cancel();
      _cooldown = null;
      _stop();
    }
    notifyListeners();
    if (actionable && tx.needsAccessSync && !_restored) unawaited(restore());
  }

  void _listen() {
    if (!active || _paused) return;
    _stop();
    final revision = _revision;
    final service = repository.service;
    final stream = allowPayment
        ? service.watchInvoice(_id)
        : service.invoice(_id).asStream();
    _deadline = Timer(const Duration(seconds: 45), () {
      if (revision == _revision) _failed(TimeoutException('invoice'));
    });
    _watch = stream.listen(
      (value) {
        if (revision == _revision) _accept(value);
      },
      onError: (Object failure) {
        if (revision == _revision) _failed(failure);
      },
    );
  }

  void check({bool elapsed = false}) {
    if (elapsed) _elapsed = true;
    if (!active || busy || _paused || (!elapsed && !canCheck)) return;
    action = InvoiceAction.check;
    if (!elapsed) {
      _cooldown = Timer(const Duration(seconds: 4), () {
        _cooldown = null;
        if (active) notifyListeners();
      });
    }
    notifyListeners();
    _listen();
  }

  void pause() {
    if (_paused || !active || !allowPayment) return;
    _paused = true;
    if (!busy || action == InvoiceAction.check) {
      _stop();
      action = null;
    }
    notifyListeners();
  }

  void resume() {
    if (!_paused || !active) return;
    _paused = false;
    if (busy) return;
    final tx = snapshot?.transaction;
    if (tx != null && tx.status.terminal && !tx.needsAccessSync) {
      notifyListeners();
      return;
    }
    // Never redisplay a pre-suspend QR, even during a manual check cooldown.
    snapshot = null;
    error = null;
    notifyListeners();
    _listen();
  }

  Future<void> cancel() async {
    if (!canCancel) return;
    await _mutate(InvoiceAction.cancel, () async {
      final result = await repository.service.cancelInvoice(_id);
      if (active) _accept(result);
    });
  }

  Future<void> regenerate() async {
    final tx = snapshot?.transaction;
    if (!actionable ||
        tx == null ||
        tx.status != PaymentStatus.expired ||
        busy ||
        _paused)
      return;
    await _mutate(InvoiceAction.regenerate, () async {
      final id = await repository.regenerate(tx, current: () => active);
      if (!active) return;
      _id = id;
      _restored = false;
      snapshot = null;
      action = null;
      notifyListeners();
      _listen();
    });
  }

  Future<void> restore() async {
    if (busy || !actionable || snapshot?.transaction.needsAccessSync != true)
      return;
    _restored = true;
    await _mutate(InvoiceAction.restore, () async {
      await repository.service.restore();
      if (!active) return;
      action = null;
      notifyListeners();
      _listen();
    });
  }

  Future<void> _mutate(
    InvoiceAction operation,
    Future<void> Function() run,
  ) async {
    _stop();
    error = null;
    action = operation;
    notifyListeners();
    try {
      await run();
    } on Exception catch (failure) {
      _failed(failure);
      // An interrupted cancellation may have reached the server. Its result
      // must be re-read before any code or another checkout is offered.
      if (operation != InvoiceAction.regenerate) _listen();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    _cooldown?.cancel();
    unawaited(_account.cancel());
    super.dispose();
  }
}
