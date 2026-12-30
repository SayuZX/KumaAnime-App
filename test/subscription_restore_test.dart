import 'dart:convert';

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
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
      : super(auth, _Factors(auth), InternalUserDetails(
          userInfo: InternalUserInfo(uid: 'owner', isAnonymous: false, isEmailVerified: true),
          providerData: [],
        ));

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

  test('restore requests reconciliation and reads the refreshed period, not the sync flag', () async {
    final calls = <String>[];
    final state = await http.runWithClient(
      SubscriptionService.instance.restore,
      () => MockClient((request) async {
        final action = request.url.pathSegments.last;
        calls.add(action);
        if (action == 'subscriptionSyncAccess') {
          expect(jsonDecode(request.body), {'reconcile': true});
          return http.Response(jsonEncode({'uid': 'owner', 'active': true}), 200);
        }
        expect(action, 'subscriptionGetState');
        return http.Response(jsonEncode({
          'serverTimeMs': 1800000000000,
          'entitlement': {'tierId': 'weekly', 'active': false},
        }), 200);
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
      await expectLater(restore, throwsA(isA<MonetizationException>()
          .having((error) => error.reason, 'reason', 'invalid_response')));
    }
  });
}
