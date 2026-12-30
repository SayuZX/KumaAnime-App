import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';

class _Auth extends FirebaseAuthPlatform {
  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;

  @override
  late final UserPlatform currentUser = _Owner(this);
}

class _Factors extends MultiFactorPlatform {
  _Factors(super.auth);
}

class _Owner extends UserPlatform {
  _Owner(FirebaseAuthPlatform auth)
    : super(
        auth,
        _Factors(auth),
        InternalUserDetails(
          userInfo: InternalUserInfo(
            uid: 'owner',
            isAnonymous: false,
            isEmailVerified: true,
          ),
          providerData: [],
        ),
      );

  @override
  Future<String?> getIdToken(bool forceRefresh) async => 'test-owner';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = FirebaseAuthPlatform.instance;
  setUpAll(() async {
    setupFirebaseCoreMocks();
    FirebaseAuthPlatform.instance = _Auth();
    await Firebase.initializeApp();
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDownAll(() {
    FirebaseAuthPlatform.instance = original;
    TestFirebaseCoreHostApi.setUp(null);
  });

  test('concurrent checkout retries share one reservation and cancellation settles it', () async {
    final service = SubscriptionService.instance;
    final requests = <String>[];
    final tier = SubscriptionTier.fromMap({'id': 'month', 'price': 29000}, 0)!;
    Future<CheckoutSession> checkout() =>
        service.checkoutTier(tier, method: 'qris', gateway: 'axiom');
    await http.runWithClient(
      () async {
        final first = await Future.wait([checkout(), checkout()]);
        expect(first.first.transactionId, first.last.transactionId);
        expect(requests, hasLength(1));
        final result = await service.cancelInvoice(first.first.transactionId);
        expect(result.transaction.status, PaymentStatus.cancelled);
        await checkout();
        expect(requests, hasLength(2));
        expect(requests.first, isNot(requests.last));
      },
      () => MockClient((request) async {
        final data = jsonDecode(request.body) as Map;
        const payment = {
          'kind': 'subscription',
          'currency': 'IDR',
          'gateway': 'axiom',
          'method': 'qris',
          'amount': 29000,
        };
        if (request.url.pathSegments.last == 'subscriptionCancel') {
          expect(data, {'transactionId': 'invoice-1'});
          return http.Response(
            jsonEncode({
              'serverTimeMs': 1800000001000,
              'transaction': {
                ...payment,
                'id': 'invoice-1',
                'requestId': requests.first,
                'status': 'cancelled',
              },
            }),
            200,
          );
        }
        expect(request.url.pathSegments.last, 'subscriptionCheckout');
        requests.add(data['requestId'] as String);
        return http.Response(
          jsonEncode({
            ...payment,
            'serverTimeMs': 1800000000000,
            'transactionId': 'invoice-${requests.length}',
            'status': 'pending',
          }),
          200,
        );
      }),
    );
  });

  test('cancel accepts settlement winning the race but refuses a mismatched or open invoice', () async {
    Future<InvoiceState> cancel(String id, String status) => http.runWithClient(
      () => SubscriptionService.instance.cancelInvoice('invoice-A'),
      () => MockClient(
        (request) async => http.Response(
          jsonEncode({
            'serverTimeMs': 1800000001000,
            'transaction': {
              'id': id,
              'kind': 'subscription',
              'currency': 'IDR',
              'gateway': 'axiom',
              'method': 'qris',
              'amount': 29000,
              'status': status,
            },
          }),
          200,
        ),
      ),
    );
    expect(
      (await cancel('invoice-A', 'paid')).transaction.status,
      PaymentStatus.paid,
    );
    final invalid = throwsA(
      isA<MonetizationException>().having(
        (e) => e.reason,
        'reason',
        'invalid_response',
      ),
    );
    await expectLater(cancel('invoice-B', 'cancelled'), invalid);
    await expectLater(cancel('invoice-A', 'pending'), invalid);
  });

  test('restoring while an old state request is outstanding never reuses the unpaid snapshot', () async {
    final service = SubscriptionService.instance;
    final previous = Completer<http.Response>();
    final started = Completer<void>();
    var reads = 0;
    await http.runWithClient(
      () async {
        final old = service.fetchState();
        await started.future;
        final restored = await service.restore();
        previous.complete(
          http.Response(jsonEncode({'serverTimeMs': 1800000000000}), 200),
        );
        expect((await old).entitlement.active, isFalse);
        expect(restored.entitlement.active, isTrue);
        expect(reads, 2);
      },
      () => MockClient((request) async {
        if (request.url.pathSegments.last == 'subscriptionSyncAccess') {
          return http.Response(
            jsonEncode({'uid': 'owner', 'active': true}),
            200,
          );
        }
        if (++reads == 1) {
          started.complete();
          return previous.future;
        }
        return http.Response(
          jsonEncode({
            'serverTimeMs': 1800000001000,
            'entitlement': {
              'tierId': 'monthly',
              'active': true,
              'activeUntil': 1800050000000,
            },
          }),
          200,
        );
      }),
    );
  });

  test('restore requests reconciliation and reads the refreshed period, not the sync flag', () async {
    final calls = <String>[];
    final state = await http.runWithClient(
      SubscriptionService.instance.restore,
      () => MockClient((request) async {
        final action = request.url.pathSegments.last;
        calls.add(action);
        if (action == 'subscriptionSyncAccess') {
          expect(jsonDecode(request.body), {'reconcile': true});
          return http.Response(
            jsonEncode({'uid': 'owner', 'active': true}),
            200,
          );
        }
        expect(action, 'subscriptionGetState');
        return http.Response(
          jsonEncode({
            'serverTimeMs': 1800000000000,
            'entitlement': {'tierId': 'weekly', 'active': false},
          }),
          200,
        );
      }),
    );
    expect(calls, ['subscriptionSyncAccess', 'subscriptionGetState']);
    expect(state.entitlement.active, isFalse);
  });

  test('restore rejects a mismatched owner or invalid access flag before reading a plan', () async {
    for (final sync in [
      {'uid': 'other', 'active': true},
      {'uid': 'owner', 'active': 'true'},
    ]) {
      final restore = http.runWithClient(
        SubscriptionService.instance.restore,
        () => MockClient((request) async {
          expect(request.url.pathSegments.last, 'subscriptionSyncAccess');
          return http.Response(jsonEncode(sync), 200);
        }),
      );
      await expectLater(
        restore,
        throwsA(
          isA<MonetizationException>().having(
            (error) => error.reason,
            'reason',
            'invalid_response',
          ),
        ),
      );
    }
  });
}
