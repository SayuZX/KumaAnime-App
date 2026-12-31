import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/billingUpdates.dart';
import 'package:kumaanime/core/monetization/checkoutRequests.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';

void main() {
  const direct = BillingDistribution(android: true, direct: true);
  const store = BillingDistribution(android: true, direct: false);
  const other = BillingDistribution(android: false, direct: true);
  const time = 1800000000000;
  const qr =
      '00020101021226620014COM.GO-JEK.WWW011993600914349052630340210G4905263030303UKE'
      '51440014ID.CO.QRIS.WWW0215AID0607336128660303UKE5204341453033605802ID5904Test6007BANDUNG'
      '610540284540815000.0062475036c032f87c-f773-4619-aefa-675e1f06f9210703A016304605D';
  const catalog = {
    'gateway': 'axiom',
    'currency': 'IDR',
    'methods': ['qris', 'google_play', 'bni_va', 'qris', 'fake'],
    'freeBenefits': ['Free'],
    'tiers': [
      {'id': 'weekly', 'price': 15000},
      {
        'id': 'monthly',
        'price': 55000,
        'grants': {
          'watchQuotaLimit': 0,
          'featureIds': ['stickers'],
        },
      },
    ],
  };
  const payment = {
    'id': 'invoice1',
    'kind': 'subscription',
    'status': 'pending',
    'amount': 15000,
    'currency': 'IDR',
    'method': 'qris',
    'gateway': 'axiom',
    'expiresAt': time + 300000,
    'createdAt': time,
    'fee': 100,
    'payload': {'qrString': qr, 'deepLink': 'never display', 'vaNumber': '123'},
  };
  const response = {
    'serverTimeMs': time,
    'access': {'visible': true, 'tester': true},
    'catalog': catalog,
    'entitlement': {
      'tierId': 'weekly',
      'active': true,
      'activeUntil': time + 500000,
      'nextTierName': 'Monthly',
      'nextActiveUntil': time + 1000000,
    },
    'transactions': [payment],
  };

  test(
    'direct Android parses scheduled plans, benefits and pending invoice',
    () {
      final state = SubscriptionState.fromMap(response, distribution: direct);
      expect(state.catalog.methods, ['qris']);
      expect(state.catalog.freeBenefits, ['Free']);
      expect(state.catalog.tiers.last.grants.watchQuotaLimit, 0);
      expect(state.catalog.tiers.first.grants.watchQuotaLimit, isNull);
      expect(state.entitlement.active, isTrue);
      expect(state.entitlement.nextTierName, 'Monthly');
      expect(
        state.entitlement.nextActiveUntil!.millisecondsSinceEpoch,
        time + 1000000,
      );
      final tx = state.transactions.single;
      expect(tx.payload, {'qrString': qr, 'merchantName': 'Test'});
      expect(tx.fee, 100);
      expect(
        tx.expiresAt!.difference(state.serverTime),
        const Duration(minutes: 5),
      );
      expect(direct.allows('axiom', 'bni_va'), isFalse);
      expect(direct.allows('axiom', 'qris'), isTrue);
    },
  );

  test(
    'store builds and other platforms retain periods but never instructions',
    () {
      for (final distribution in [store, other]) {
        final state = SubscriptionState.fromMap(
          response,
          distribution: distribution,
        );
        expect(state.catalog.methods, isEmpty);
        expect(state.entitlement.active, isTrue);
        expect(state.transactions.single.payload, isEmpty);
        expect(state.transactions.single.method, 'qris');
      }
    },
  );

  test(
    'no fallback when QRIS is unavailable or a retired gateway is configured',
    () {
      for (final fields in [
        {'methods': []},
        {
          'methods': ['google_play', 'bni_va', 'gopay'],
        },
        {'currency': 'USD'},
        for (final gateway in [
          'google_play',
          'midtrans',
          'custom',
          'sociabuzz',
          'autogopay',
        ])
          {'gateway': gateway},
      ]) {
        final state = SubscriptionState.fromMap({
          ...response,
          'catalog': {...catalog, ...fields},
        }, distribution: direct);
        expect(state.catalog.methods, isEmpty);
        expect(state.transactions.single.payload, isEmpty);
      }
    },
  );

  test(
    'hidden access cannot expose checkout even with stale catalog methods',
    () {
      final state = SubscriptionState.fromMap({
        ...response,
        'access': {'visible': false},
      }, distribution: direct);
      expect(state.catalog.methods, isEmpty);
      expect(state.transactions.single.payload, isEmpty);
      expect(state.entitlement.active, isTrue);
    },
  );
  test('transit cannot revive expired access, QR instructions or pending benefits', () {
    final state = SubscriptionState.fromMap({
      ...response,
      'transactions': [{...payment, 'entitlementApplied': true}],
    }, distribution: direct, transit: const Duration(seconds: 500));
    expect(state.entitlement.active, isFalse);
    expect(state.openInvoice!.qrString, isNull);
    expect(state.openInvoice!.entitlementApplied, isFalse);
    final invoice = InvoiceState.fromMap({
      'serverTimeMs': time,
      'transaction': payment,
    }, transit: const Duration(minutes: 5));
    expect(invoice.transaction.payload, isEmpty);
    for (final fields in [
      {'active': false, 'lifetime': true},
      {'active': true, 'lifetime': 'true'},
      {'active': true, 'lifetime': true, 'sandbox': true},
      {'active': true, 'lifetime': true, 'tierId': ' '},
    ]) {
      final grant = Entitlement.fromMap({'tierId': 'weekly', ...fields},
          serverTime: state.serverTime);
      expect(grant.active, isFalse);
    }
  });

  test('ambiguous duration, duplicate ids and invalid quote metadata fail closed', () {
    final state = SubscriptionState.fromMap({
      ...response,
      'catalog': {
        ...catalog,
        'unavailableReason': 'provider_maintenance',
        'tiers': [
          {'id': 'duplicate', 'price': 1000},
          {'id': 'duplicate', 'price': 5000},
          {'id': 'negative', 'price': 5000, 'durationDays': -3},
          {'id': 'fake', 'price': 5000, 'period': 'lifetime', 'durationDays': 7},
          {'id': 'bad', 'price': 5000, 'quoteId': 'invalid'},
          {'id': 'valid', 'price': 5000, 'durationDays': 7},
        ],
      },
    }, distribution: direct);
    expect(state.catalog.tiers.single.id, 'valid');
    expect(state.catalog.canCheckout, isFalse);
    expect(state.openInvoice!.qrString, isNull);
  });

  test('checkout exposes only pending, unexpired AXIOM instructions', () {
    const session = {
      'transactionId': 'invoice1',
      'gateway': 'axiom',
      'status': 'pending',
      'currency': 'IDR',
      'amount': 15000,
      'serverTimeMs': time,
      'expiresAtMs': time + 300000,
      'payload': {'qrString': qr, 'qrImageUrl': 'never display'},
    };
    CheckoutSession parse(
      Map<String, dynamic> fields, [
      BillingDistribution policy = direct,
    ]) => CheckoutSession.fromMap(
      {...session, ...fields},
      'Weekly',
      distribution: policy,
    );
    expect(parse({}).payload, {'qrString': qr, 'merchantName': 'Test'});
    expect(parse({}, store).payload, isEmpty);
    expect(parse({'status': 'paid'}).payload, isEmpty);
    expect(parse({'status': 'unknown'}).payload, isEmpty);
    expect(parse({'expiresAtMs': time}).payload, isEmpty);
    expect(
      parse({
        'payload': {'qrString': 'https://example.test'},
      }).payload,
      isEmpty,
    );
    expect(parse({'gateway': 'midtrans'}).payload, isEmpty);
    expect(parse({'method': 'gopay'}).payload, isEmpty);
    expect(parse({'kind': 'donation'}).payload, isEmpty);
  });

  test(
    'instructions are bound to the merchant, amount, CRC and live server clock',
    () {
      PaymentTransaction parse(Map<String, dynamic> fields) =>
          PaymentTransaction.fromMap(
            'order',
            {...payment, ...fields},
            distribution: direct,
            serverTime: DateTime.fromMillisecondsSinceEpoch(time),
          );
      expect(
        parse({
          'payload': {'qrString': qr, 'merchantName': 'Test'},
        }).merchantName,
        'Test',
      );
      expect(parse({'amount': 15001}).qrString, isNull);
      expect(parse({'amount': 15000.99}).qrString, isNull);
      expect(
        parse({
          'payload': {'qrString': qr, 'merchantName': 'Someone Else'},
        }).qrString,
        isNull,
      );
      expect(
        parse({
          'payload': {'qrString': qr.replaceFirst('605D', '605E')},
        }).qrString,
        isNull,
      );
      expect(
        parse({
          'payload': {'qrString': qr.replaceFirst('010212', '010211')},
        }).qrString,
        isNull,
      );
      expect(
        parse({
          'payload': {
            'qrImageUrl': 'https://example.invalid/x',
            'base64': 'data:',
          },
        }).payload,
        isEmpty,
      );
      expect(
        PaymentTransaction.fromMap(
          'order',
          payment,
          distribution: direct,
        ).qrString,
        isNull,
      );
      for (final issue in [
        'qris_inactive',
        'gateway_unavailable',
        'payment_unverified',
      ]) {
        final tx = parse({'issue': issue});
        expect(tx.issue, issue);
        expect(tx.qrString, isNull);
      }
    },
  );

  test('outages cannot expose a stale checkout method or code, even with an open order', () {
    for (final reason in ['qris_inactive', 'gateway_unavailable']) {
      final state = SubscriptionState.fromMap({
        ...response,
        'catalog': {...catalog, 'unavailableReason': reason},
      }, distribution: direct);
      expect(state.catalog.unavailableReason, reason);
      expect(state.catalog.canCheckout, isFalse);
      expect(state.openInvoice!.id, 'invoice1');
      expect(state.openInvoice!.qrString, isNull);
    }
  });

  test('terminal and legacy transactions retain history without payment instructions', () {
    final page = PaymentPage.fromMap(
      {
        'hasMore': true,
        'transactions': [
          {
            ...payment,
            'status': 'paid',
            'entitlementApplied': true,
            'activeFrom': time,
          },
          {...payment, 'id': 'old1', 'gateway': 'midtrans'},
          {
            ...payment,
            'id': 'old2',
            'gateway': 'google_play',
            'method': 'google_play',
          },
          {...payment, 'id': 'old3', 'method': 'bni_va'},
          {...payment, 'id': 'old4', 'expiresAt': time},
          {...payment, 'id': 'donation', 'kind': 'donation'},
        ],
      },
      distribution: direct,
      serverTime: DateTime.fromMillisecondsSinceEpoch(time),
    );
    expect(page.hasMore, isTrue);
    expect(page.transactions.first.entitlementApplied, isTrue);
    expect(page.transactions.first.activeFrom!.millisecondsSinceEpoch, time);
    expect(page.transactions[2].method, 'google_play');
    expect(page.transactions.last.isDonation, isTrue);
    expect(page.transactions.map((tx) => tx.payload), everyElement(isEmpty));
    expect(
      () => InvoiceState.fromMap({'transaction': payment}),
      throwsA(isA<MonetizationException>()),
    );
  });

  test(
    'lost response survives concurrent attempts, restart and account switch',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      CheckoutRequests open() => CheckoutRequests(FlutterSecureStorage());
      final tiers = SubscriptionCatalog.fromMap(
        catalog,
        distribution: direct,
      ).tiers;
      var requests = open();
      Future<String> reserve(String uid) => requests.reserve(uid, tiers.first);
      final attempts = await Future.wait([reserve('owner'), reserve('owner')]);
      final id = attempts.first;
      expect(id, matches(RegExp(r'^[a-zA-Z0-9_-]{16,80}$')));
      expect(attempts.last, id);
      // No response: the original process exits before seeing an invoice ID.
      requests = open();
      expect(await reserve('other'), isNot(id));
      expect(await requests.reserve('owner', tiers.last), isNot(id));
      expect(await reserve('owner'), id);
      PaymentTransaction result(String status) => PaymentTransaction.fromMap(
        'invoice1',
        {...payment, 'status': status, 'requestId': id},
      );
      await requests.settle('owner', [
        result('pending'),
        PaymentTransaction.fromMap('old', {
          ...payment,
          'gateway': 'midtrans',
          'status': 'expired',
          'requestId': id,
        }),
      ]);
      expect(await reserve('owner'), id);
      await requests.settle('owner', [result('expired')]);
      final renewal = await reserve('owner');
      expect(renewal, isNot(id));
      await requests.settle('owner', [result('expired')]);
      requests = open();
      expect(await reserve('owner'), renewal);
      await requests.settle('owner', [
        PaymentTransaction.fromMap('invoice2', {
          ...payment,
          'status': 'cancelled',
          'requestId': renewal,
        }),
      ]);
      requests = open();
      expect(await reserve('owner'), isNot(renewal));
    },
  );

  test('paid but unapplied orders keep their retry id until the grant is committed', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final requests = CheckoutRequests(FlutterSecureStorage());
    final tier = SubscriptionTier.fromMap({'id': 'month', 'price': 15000}, 0)!;
    final id = await requests.reserve('user', tier);
    PaymentTransaction paid(bool applied) => PaymentTransaction.fromMap('receipt', {
      ...payment, 'requestId': id, 'status': 'paid', 'entitlementApplied': applied,
    });
    await requests.settle('user', [paid(false)]);
    expect(await requests.reserve('user', tier), id);
    await requests.settle('user', [paid(true)]);
    expect(await requests.reserve('user', tier), isNot(id));
  });

  testWidgets(
    'invalidations coalesce during load and terminal result stops polling',
    (tester) async {
      final events = StreamController<void>.broadcast();
      final accounts = StreamController<void>.broadcast();
      final first = Completer<int>();
      final values = <int>[];
      var calls = 0;
      billingUpdates<int>(
        accountChanges: accounts.stream,
        invalidations: [events.stream],
        interval: const Duration(seconds: 8),
        load: () => ++calls == 1 ? first.future : Future.value(2),
        terminal: (v) => v == 2,
      ).listen(values.add);
      events
        ..add(null)
        ..add(null);
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 1);
      first.complete(1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(values, [2]);
      expect(events.hasListener, isFalse);
      expect(accounts.hasListener, isFalse);
      await tester.pump(const Duration(seconds: 20));
      expect(calls, 2);
      unawaited(events.close());
      unawaited(accounts.close());
    },
  );

  testWidgets(
    'network failure retries; account change discards pending result',
    (tester) async {
      final accounts = StreamController<void>.broadcast();
      final lateResponse = Completer<int>();
      final values = <int>[];
      final errors = <Object>[];
      var calls = 0;
      billingUpdates<int>(
        accountChanges: accounts.stream,
        interval: const Duration(seconds: 8),
        load: () async {
          if (++calls == 1) throw TimeoutException('offline');
          return lateResponse.future;
        },
      ).listen(values.add, onError: errors.add);
      await tester.pump();
      expect(errors.single, isA<TimeoutException>());
      await tester.pump(const Duration(seconds: 8));
      expect(calls, 2);
      accounts.add(null);
      await tester.pump();
      lateResponse.complete(1);
      await tester.pump(const Duration(seconds: 20));
      expect(errors.last, isA<MonetizationException>());
      expect(values, isEmpty);
      expect(accounts.hasListener, isFalse);
      expect(calls, 2);
      unawaited(accounts.close());
    },
  );

  testWidgets('permission loss ends the watch instead of retrying protected reads', (tester) async {
    final accounts = StreamController<void>.broadcast();
    final errors = <Object>[];
    var calls = 0;
    var closed = false;
    billingUpdates<int>(
      accountChanges: accounts.stream,
      interval: const Duration(seconds: 8),
      load: () async {
        calls++;
        throw const MonetizationException('permission-denied', 'feature_disabled');
      },
    ).listen((_) => fail('Unexpected state'), onError: errors.add, onDone: () => closed = true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(calls, 1);
    expect(errors.single, isA<MonetizationException>());
    expect(closed, isTrue);
    expect(accounts.hasListener, isFalse);
    await accounts.close();
  });

  testWidgets('expiry notifies while a slow refresh is outstanding without a parallel poll', (tester) async {
    final accounts = StreamController<void>.broadcast();
    final next = Completer<int>();
    var calls = 0;
    final values = <int>[];
    final watch = billingUpdates<int>(
      accountChanges: accounts.stream,
      interval: const Duration(seconds: 8),
      expiresAfter: (v) => const Duration(seconds: 10),
      load: () => ++calls == 1 ? Future.value(1) : next.future,
    ).listen(values.add);
    await tester.pump();
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 2);
    expect(values, [1, 1]);
    unawaited(watch.cancel());
    next.complete(2);
    await tester.pump();
    expect(accounts.hasListener, isFalse);
    unawaited(accounts.close());
  });

  test('cancelling a page removes listeners and pending timer', () async {
    final events = StreamController<void>.broadcast();
    final delivered = Completer<int>();
    const interval = Duration(seconds: 8);
    late Timer poll;
    final listener = runZoned(
      () => billingUpdates<int>(
        accountChanges: events.stream,
        interval: interval,
        load: () async => 1,
      ).listen(delivered.complete),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration == interval) poll = timer;
          return timer;
        },
      ),
    );
    expect(await delivered.future, 1);
    expect(poll.isActive, isTrue);
    await listener.cancel();
    expect(events.hasListener, isFalse);
    expect(poll.isActive, isFalse);
    await events.close();
  });
}
