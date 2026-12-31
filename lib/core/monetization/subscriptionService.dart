import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kumaanime/core/monetization/billingUpdates.dart';
import 'package:kumaanime/core/monetization/checkoutRequests.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';

const _invalidResponse = MonetizationException('internal', 'invalid_response');

Future<Map<String, dynamic>> _request(
  String name, [
  Map<String, dynamic> data = const {},
]) => callNovaFunction(name, data).timeout(
  const Duration(seconds: 35),
  onTimeout: () => throw const MonetizationException(
    'deadline-exceeded',
    'backend_unavailable',
  ),
);

DateTime _serverTime(Map<String, dynamic> m) {
  final ms = m['serverTimeMs'];
  if (ms is! int || ms <= 0 || ms > 8640000000000000) throw _invalidResponse;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

PaymentTransaction _transaction(
  Object? raw,
  BillingDistribution policy,
  DateTime? serverTime,
) {
  final m = MonetizationRead.map(raw);
  final id = MonetizationRead.str(m['id']);
  if (id.isEmpty) throw _invalidResponse;
  return PaymentTransaction.fromMap(
    id,
    m,
    distribution: policy,
    serverTime: serverTime,
  );
}

class SubscriptionState {
  final bool visible;
  final bool tester;
  final SubscriptionCatalog catalog;
  final Entitlement entitlement;
  final List<PaymentTransaction> transactions;
  final DateTime serverTime;

  const SubscriptionState({
    this.visible = true,
    required this.tester,
    required this.catalog,
    required this.entitlement,
    required this.transactions,
    required this.serverTime,
  });

  PaymentTransaction? get openInvoice =>
      transactions.where((tx) => tx.isQris && !tx.status.terminal).firstOrNull;

  factory SubscriptionState.fromMap(
    Map<String, dynamic> m, {
    BillingDistribution? distribution,
    Duration transit = Duration.zero,
  }) {
    final time = _serverTime(m).add(transit);
    final access = MonetizationRead.map(m['access']);
    const readOnly = BillingDistribution(android: false, direct: false);
    final visible = access['visible'] == true;
    final policy = visible
        ? distribution ?? BillingDistribution.current
        : readOnly;
    final catalog = SubscriptionCatalog.fromMap(
      MonetizationRead.map(m['catalog']),
      distribution: policy,
    );
    return SubscriptionState(
      visible: visible,
      tester: access['tester'] == true,
      serverTime: time,
      catalog: catalog,
      entitlement: Entitlement.fromMap(
        MonetizationRead.map(m['entitlement']),
        serverTime: time,
      ),
      transactions: PaymentPage.fromMap(
        m,
        distribution: catalog.methods.isEmpty ? readOnly : policy,
        serverTime: time,
      ).transactions,
    );
  }
}

class PaymentPage {
  final List<PaymentTransaction> transactions;
  final bool hasMore;

  const PaymentPage({required this.transactions, required this.hasMore});

  factory PaymentPage.fromMap(
    Map<String, dynamic> m, {
    BillingDistribution? distribution,
    DateTime? serverTime,
  }) {
    final policy = distribution ?? BillingDistribution.current;
    return PaymentPage(
      transactions: MonetizationRead.list(m['transactions'])
          .map((raw) => _transaction(raw, policy, serverTime))
          .toList(growable: false),
      hasMore: m['hasMore'] == true,
    );
  }
}

class InvoiceState {
  final PaymentTransaction transaction;
  final DateTime serverTime;

  // Include transit time conservatively so a delayed reply cannot extend a code's life.
  final Duration transit;
  const InvoiceState({
    required this.transaction,
    required this.serverTime,
    this.transit = Duration.zero,
  });

  factory InvoiceState.fromMap(
    Map<String, dynamic> m, {
    Duration transit = Duration.zero,
  }) {
    final time = _serverTime(m);
    return InvoiceState(
      transaction: _transaction(
        m['transaction'],
        BillingDistribution.current,
        time.add(transit),
      ),
      transit: transit,
      serverTime: time,
    );
  }
}

class SubscriptionService {
  SubscriptionService._();

  static final SubscriptionService instance = SubscriptionService._();
  static final _membership = StreamController<String>.broadcast();
  static Stream<String> get membershipChanges => _membership.stream;
  (String, bool, DateTime?, bool)? _lastAccess;
  final _requests = CheckoutRequests(FlutterSecureStorage());
  final _states = <String, Future<SubscriptionState>>{};
  final _orders =
      <String, ({SubscriptionTier tier, Future<CheckoutSession> result})>{};
  final _changed = StreamController<String>.broadcast();

  Stream<void> get accountChanges {
    final auth = FirebaseAuth.instance;
    final uid = auth.currentUser?.uid;
    return auth
        .authStateChanges()
        .where((user) => user?.uid != uid)
        .take(1)
        .map<void>((_) {});
  }

  Future<void> _settle(
    String uid,
    Iterable<PaymentTransaction> transactions,
  ) async {
    if (!BillingDistribution.current.allows('axiom', 'qris')) return;
    try {
      await _requests.settle(uid, transactions);
    } on MonetizationException {
      // A read remains usable if storage is unavailable. Checkout itself fails
      // closed or replays the previous order until its ID can be removed.
    }
    requireBillingUid(uid);
  }

  Future<SubscriptionState> fetchState() async {
    final uid = billingUid;
    return _states.putIfAbsent(uid, () {
      late final Future<SubscriptionState> pending;
      pending = _loadState(uid).then((state) {
        if (identical(_states[uid], pending)) {
          final grant = state.entitlement;
          final access = (uid, grant.active, grant.activeUntil, grant.lifetime);
          if (access != _lastAccess) {
            _lastAccess = access;
            _membership.add(uid);
          }
        }
        return state;
      }).whenComplete(() {
        if (identical(_states[uid], pending)) _states.remove(uid);
      });
      return pending;
    });
  }

  Future<SubscriptionState> _loadState(String uid) async {
    final elapsed = Stopwatch()..start();
    final state = SubscriptionState.fromMap(
      await _request('subscriptionGetState'),
      transit: elapsed.elapsed,
    );
    await _settle(uid, state.transactions);
    requireBillingUid(uid);
    return state;
  }

  void _invalidate(String uid) {
    // A request already in flight can predate an order or access change. A
    // returning page must not join it instead of reading its new membership.
    _states.remove(uid);
    _changed.add(uid);
    _membership.add(uid);
  }

  Stream<SubscriptionState> watchState() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return Stream.error(accountChanged);
    final uid = user.uid;
    const interval = Duration(seconds: 30);
    final invalidations = <Stream<void>>[
      _changed.stream.where((id) => id == uid).map<void>((_) {}),
      if (novaApiBaseUrl.isEmpty) ...[
        FirebaseFirestore.instance
            .collection('entitlements')
            .doc(uid)
            .snapshots()
            .skip(1)
            .map<void>((_) {}),
        FirebaseFirestore.instance
            .collection('payment_transactions')
            .where('uid', isEqualTo: uid)
            .orderBy('createdAt', descending: true)
            .limit(1)
            .snapshots()
            .map((s) => s.docs.isEmpty ? null : _paymentSignal(s.docs.first))
            .distinct()
            .skip(1)
            .map<void>((_) {}),
      ],
    ];
    return billingUpdates(
      accountChanges: accountChanges,
      invalidations: invalidations,
      interval: interval,
      load: fetchState,
      expiresAfter: (state) => state.entitlement.active
          ? state.entitlement.remaining
          : null,
    );
  }

  static Object _paymentSignal(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return (
      doc.id,
      data?['status'],
      data?['expiresAt'],
      data?['entitlementApplied'],
      data?['payload'] is Map && (data!['payload'] as Map).isNotEmpty,
    );
  }

  Future<PaymentPage> history({String? after}) async {
    final uid = billingUid;
    final page = PaymentPage.fromMap(
      await _request('subscriptionHistory', {
        if (after != null) 'after': after,
      }),
    );
    await _settle(uid, page.transactions);
    requireBillingUid(uid);
    return page;
  }

  Future<InvoiceState> invoice(String transactionId) =>
      _readInvoice(transactionId, cancel: false);

  Future<InvoiceState> cancelInvoice(String transactionId) =>
      _readInvoice(transactionId, cancel: true);

  Future<InvoiceState> _readInvoice(
    String transactionId, {
    required bool cancel,
  }) async {
    if (cancel && !BillingDistribution.current.allows('axiom', 'qris')) {
      throw const MonetizationException(
        'failed-precondition',
        'distribution_not_allowed',
      );
    }
    final uid = billingUid;
    final elapsed = Stopwatch()..start();
    final raw = await _request(
      cancel ? 'subscriptionCancel' : 'subscriptionInvoice',
      {'transactionId': transactionId},
    );
    requireBillingUid(uid);
    final state = InvoiceState.fromMap(raw, transit: elapsed.elapsed);
    final tx = state.transaction;
    if (tx.id != transactionId || (cancel && !tx.isQris))
      throw _invalidResponse;
    if (cancel && !tx.status.terminal) {
      if (tx.issue != null)
        throw MonetizationException('unavailable', tx.issue!);
      throw _invalidResponse;
    }
    if (tx.status.terminal && !tx.needsAccessSync) {
      await _settle(uid, [tx]);
      _invalidate(uid);
    }
    return state;
  }

  Stream<InvoiceState> watchInvoice(String transactionId) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return Stream.error(accountChanged);
    if (!RegExp(r'^[A-Za-z0-9_-]{8,100}$').hasMatch(transactionId)) {
      return Stream.error(
        const MonetizationException('invalid-argument', 'invalid_transaction'),
      );
    }
    const interval = Duration(seconds: 8);
    return billingUpdates(
      accountChanges: accountChanges,
      invalidations: novaApiBaseUrl.isEmpty
          ? [
              FirebaseFirestore.instance
                  .collection('payment_transactions')
                  .doc(transactionId)
                  .snapshots()
                  .map(_paymentSignal)
                  .distinct()
                  .skip(1)
                  .map<void>((_) {}),
            ]
          : const [],
      interval: interval,
      load: () => invoice(transactionId),
      refreshAfter: (state) {
        final until = state.transaction.expiresAt;
        if (until == null) return interval;
        final remaining = until.difference(state.serverTime) - state.transit;
        return remaining > Duration.zero && remaining < interval
            ? remaining
            : interval;
      },
      terminal: (state) =>
          state.transaction.status.terminal &&
          !state.transaction.needsAccessSync,
    );
  }

  Future<CheckoutSession> checkoutTier(
    SubscriptionTier tier, {
    required String method,
    required String gateway,
  }) async {
    if (!BillingDistribution.current.allows(gateway, method)) {
      throw const MonetizationException(
        'failed-precondition',
        'distribution_not_allowed',
      );
    }
    final uid = billingUid;
    final current = _orders[uid];
    if (current != null) {
      final prior = current.tier;
      if (prior.id == tier.id && prior.price == tier.price &&
          prior.quoteId == tier.quoteId &&
          prior.replacesTransactionId == tier.replacesTransactionId) {
        return current.result;
      }
      throw const MonetizationException(
        'failed-precondition',
        'payment_in_progress',
      );
    }
    final result = _createOrder(uid, tier, method, gateway);
    _orders[uid] = (tier: tier, result: result);
    try {
      return await result;
    } finally {
      _orders.remove(uid);
    }
  }

  Future<CheckoutSession> _createOrder(
    String uid,
    SubscriptionTier tier,
    String method,
    String gateway,
  ) async {
    final id = await _requests.reserve(uid, tier);
    requireBillingUid(uid);
    final response = await _request('subscriptionCheckout', {
      'kind': 'subscription',
      'tierId': tier.id,
      'method': method,
      'requestId': id,
      'expectedPrice': tier.price,
      'expectedGateway': gateway,
      if (tier.quoteId != null) 'expectedQuoteId': tier.quoteId,
      if (tier.replacesTransactionId != null)
        'replacesTransactionId': tier.replacesTransactionId,
    });
    final session = CheckoutSession.fromMap(response, tier.name);
    if (!RegExp(r'^[A-Za-z0-9_-]{8,100}$').hasMatch(session.transactionId) ||
        session.gateway != gateway ||
        response['amount'] is! int ||
        session.amount != tier.price ||
        (response['tierId'] ?? tier.id) != tier.id ||
        (tier.quoteId != null && response['quoteId'] != tier.quoteId) ||
        session.currency != 'IDR' ||
        session.status == PaymentStatus.unknown ||
        session.serverTime == null ||
        (response['method'] ?? method) != method ||
        (response['kind'] ?? 'subscription') != 'subscription') {
      throw _invalidResponse;
    }
    if (session.status.terminal &&
        (session.status != PaymentStatus.paid || response['entitlementApplied'] == true)) {
      await _requests.release(uid, id);
    }
    requireBillingUid(uid);
    _invalidate(uid);
    return session;
  }

  Future<SubscriptionState> restore() async {
    final uid = billingUid;
    final sync = await _request('subscriptionSyncAccess', const {
      'reconcile': true,
    });
    requireBillingUid(uid);
    if (sync['uid'] != uid || sync['active'] is! bool) throw _invalidResponse;
    _invalidate(uid);
    return fetchState();
  }
}
