import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart'
    as platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/services/second_factor.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/totp.dart';
import 'package:kumaanime/features/nchat/settings/security/verification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'nova_capture.dart';

const _factors = [
  TotpMultiFactorInfo(
    factorId: 'totp',
    uid: 'factor-a',
    displayName: 'Nova',
    enrollmentTimestamp: 1,
  ),
  TotpMultiFactorInfo(
    factorId: 'totp',
    uid: 'factor-b',
    displayName: ' Nova ',
    enrollmentTimestamp: 2,
  ),
  TotpMultiFactorInfo(
    factorId: 'totp',
    uid: 'factor-c',
    displayName: ' ',
    enrollmentTimestamp: 3,
  ),
];

class _Auth extends platform.FirebaseAuthPlatform {
  final changes = StreamController<platform.UserPlatform?>.broadcast();
  late _Resolver resolver;
  @override
  platform.UserPlatform? currentUser;

  @override
  platform.FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  platform.FirebaseAuthPlatform setInitialValues({
    platform.InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;

  @override
  Stream<platform.UserPlatform?> authStateChanges() => changes.stream;

  void switchTo(platform.UserPlatform? user) {
    currentUser = user;
    changes.add(user);
  }

  @override
  Future<platform.UserCredentialPlatform> signInWithEmailAndPassword(
    String email,
    String password,
  ) async => throw platform.FirebaseAuthMultiFactorExceptionPlatform(
    code: 'second-factor-required',
    resolver: resolver,
  );
}

class _Member extends platform.UserPlatform {
  _Member(_Auth auth, _Enrollment enrollment, {bool guest = false})
    : super(
        auth,
        enrollment,
        platform.InternalUserDetails(
          userInfo: platform.InternalUserInfo(
            uid: guest ? 'guest' : 'owner',
            email: guest ? null : 'member@example.test',
            isAnonymous: guest,
            isEmailVerified: !guest,
          ),
          providerData: [
            if (!guest)
              {
                'providerId': 'password',
                'uid': 'member@example.test',
                'email': 'member@example.test',
                'isAnonymous': false,
                'isEmailVerified': true,
              },
          ],
        ),
      );

  @override
  Future<platform.UserCredentialPlatform> reauthenticateWithCredential(
    AuthCredential credential,
  ) async => throw platform.FirebaseAuthMultiFactorExceptionPlatform(
    code: 'second-factor-required',
    resolver: (auth as _Auth).resolver,
  );
}

class _Enrollment extends platform.MultiFactorPlatform {
  _Enrollment(super.auth);
  int enrollments = 0;
  Completer<void>? pending;

  @override
  Future<MultiFactorSession> getSession() async => MultiFactorSession('session');

  @override
  Future<void> enroll(
    platform.MultiFactorAssertionPlatform assertion, {
    String? displayName,
  }) async {
    enrollments++;
    await pending?.future;
  }
}

class _Credential extends platform.UserCredentialPlatform {
  _Credential(_Auth auth, _Member member) : super(auth: auth, user: member);
}

class _Resolver extends platform.MultiFactorResolverPlatform {
  _Resolver(this.auth, this.member, List<MultiFactorInfo> hints)
    : super(hints, MultiFactorSession('challenge'));

  final _Auth auth;
  final _Member member;
  String? error;
  bool emitMember = true;
  int calls = 0;

  @override
  Future<platform.UserCredentialPlatform> resolveSignIn(
    platform.MultiFactorAssertionPlatform assertion,
  ) async {
    calls++;
    if (error case final code?) throw FirebaseAuthException(code: code);
    if (emitMember) auth.switchTo(member);
    return _Credential(auth, member);
  }
}

class _Secret extends platform.TotpSecretPlatform {
  _Secret(DateTime? deadline) : super(30, 6, deadline, null, 'TESTONLY');

  @override
  Future<String> generateQrCodeUrl({String? accountName, String? issuer}) async =>
      'otpauth://totp/$issuer:$accountName?secret=$secretKey';
}

class _Totp extends platform.TotpMultiFactorGeneratorPlatform {
  final ids = <String>[];
  DateTime? deadline;
  Completer<void>? pending;

  @override
  Future<platform.TotpSecretPlatform> generateSecret(
    MultiFactorSession session,
  ) async => _Secret(deadline);

  @override
  Future<platform.MultiFactorAssertionPlatform> getAssertionForEnrollment(
    platform.TotpSecretPlatform secret,
    String oneTimePassword,
  ) async {
    await pending?.future;
    return platform.MultiFactorAssertionPlatform();
  }

  @override
  Future<platform.MultiFactorAssertionPlatform> getAssertionForSignIn(
    String enrollmentId,
    String oneTimePassword,
  ) async {
    ids.add(enrollmentId);
    await pending?.future;
    return platform.MultiFactorAssertionPlatform();
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const privacy = MethodChannel('nova/nchat/privacy');
  final originalAuth = platform.FirebaseAuthPlatform.instance;
  final originalGenerator = platform.TotpMultiFactorGeneratorPlatform.instance;
  final auth = _Auth();
  final l = lookupAppLocalizations(const Locale('en'));
  late _Totp generator;
  late _Enrollment enrollment;
  late _Member member;
  late List<bool> secure;

  setUpAll(() async {
    await loadNovaFonts();
    setupFirebaseCoreMocks();
    platform.FirebaseAuthPlatform.instance = auth;
    await Firebase.initializeApp();
  });

  setUp(() {
    generator = _Totp();
    platform.TotpMultiFactorGeneratorPlatform.instance = generator;
    enrollment = _Enrollment(auth);
    member = _Member(auth, enrollment);
    auth.currentUser = member;
    auth.resolver = _Resolver(auth, member, [_factors.first]);
    secure = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(privacy, (call) async {
      secure.add(call.arguments as bool);
      return null;
    });
  });

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(privacy, null);
    platform.TotpMultiFactorGeneratorPlatform.instance = originalGenerator;
  });

  tearDownAll(() async {
    await auth.changes.close();
    platform.FirebaseAuthPlatform.instance = originalAuth;
    TestFirebaseCoreHostApi.setUp(null);
  });

  Future<BuildContext> open(WidgetTester tester, {bool landscape = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = landscape
        ? const Size(812, 375)
        : const Size(375, 812);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(landscape ? AppColors.light : AppColors.dark),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(landscape ? 1.35 : 1),
          ),
          child: child!,
        ),
        home: const Scaffold(body: Text('Account')),
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.byType(Scaffold));
  }

  Future<UserCredential> challenge(BuildContext context, {bool login = false}) {
    final firebase = FirebaseAuth.instance;
    return withSecondFactor(
      () => login
          ? firebase.signInWithEmailAndPassword(
              email: 'member@example.test',
              password: 'test-only',
            )
          : firebase.currentUser!.reauthenticateWithCredential(
              EmailAuthProvider.credential(
                email: 'member@example.test',
                password: 'test-only',
              ),
            ),
      (resolver) => resolveAuthenticator(context, resolver),
    );
  }

  Future<void> submit(WidgetTester tester) async {
    final field = find.byType(TextField);
    await tester.ensureVisible(field);
    await tester.enterText(field, '012345');
    await tester.pump();
    await tester.tap(find.text(l.ahVerify));
    await tester.pump();
  }

  final cancelled = throwsA(
    isA<FirebaseAuthException>().having(
      (error) => error.code,
      'code',
      'cancelled-second-factor',
    ),
  );

  testWidgets('identity verification closes on account change without popping a newer route', (tester) async {
    final previous = FirebaseBootstrap.initialized;
    FirebaseBootstrap.initialized = true;
    addTearDown(() => FirebaseBootstrap.initialized = previous);
    final context = await open(tester);
    final result = verifyIdentity(context, 'owner', l.ahExport);
    await tester.pumpAndSettle();
    expect(find.text(l.ahVerifyPassword), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'test-only');
    final overlay = showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Other action')),
    );
    await tester.pumpAndSettle();
    auth.switchTo(_Member(auth, enrollment, guest: true));
    await tester.pumpAndSettle();
    expect(find.text('Other action'), findsOneWidget);
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
    expect(await result, isFalse);
    Navigator.pop(context);
    await tester.pumpAndSettle();
    await overlay;
    expect(find.text('Account'), findsOneWidget);
  });

  testWidgets('duplicate and blank factor names still select exactly one UID', (tester) async {
    final context = await open(tester, landscape: true);
    final selected = chooseAuthenticator(context, _factors, l.ncRemoveAuthenticator);
    await tester.pumpAndSettle();
    expect(find.text('Nova 1'), findsOneWidget);
    expect(find.text('Nova 2'), findsOneWidget);
    expect(find.text('${l.nsAuthenticator} 3'), findsOneWidget);
    await tester.tap(find.text('Nova 2'));
    await tester.pumpAndSettle();
    expect(await selected, 'factor-b');
  });

  testWidgets('sign-out during factor selection aborts even after the same member returns', (tester) async {
    final context = await open(tester);
    auth.resolver = _Resolver(auth, member, _factors);
    final result = expectLater(challenge(context), cancelled);
    await tester.pumpAndSettle();
    expect(find.text('Nova 2'), findsOneWidget);
    auth.switchTo(null);
    auth.switchTo(member);
    await tester.pumpAndSettle();
    expect(find.byType(AppSheetOption), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(generator.ids, isEmpty);
    await result;
  });

  testWidgets('reauthentication retries the selected TOTP, not a phone hint or the first factor', (tester) async {
    final context = await open(tester);
    auth.resolver = _Resolver(auth, member, [
      const PhoneMultiFactorInfo(
        displayName: 'Phone',
        phoneNumber: 'test',
        enrollmentTimestamp: 0,
        factorId: 'phone',
        uid: 'phone',
      ),
      ..._factors,
    ])..error = 'code-expired';
    final result = challenge(context);
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsNothing);
    await tester.tap(find.text('Nova 2'));
    await tester.pumpAndSettle();
    await submit(tester);
    await tester.pumpAndSettle();
    expect(find.text(l.nsAuthenticatorInvalid), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    auth.resolver.error = null;
    await submit(tester);
    await tester.pumpAndSettle();
    expect((await result).user?.uid, 'owner');
    expect(generator.ids, ['factor-b', 'factor-b']);
  });

  testWidgets('guest sign-in can emit the authenticated member before the resolver returns', (tester) async {
    final context = await open(tester);
    auth.currentUser = _Member(auth, enrollment, guest: true);
    final result = challenge(context, login: true);
    await tester.pumpAndSettle();
    await submit(tester);
    await tester.pumpAndSettle();
    expect((await result).user?.uid, 'owner');
    expect(generator.ids, ['factor-a']);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('guest sign-in waits for the matching Firebase user after the resolver returns', (tester) async {
    final context = await open(tester);
    auth.currentUser = _Member(auth, enrollment, guest: true);
    auth.resolver.emitMember = false;
    final result = challenge(context, login: true);
    await tester.pumpAndSettle();
    await submit(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(auth.resolver.calls, 1);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    auth.switchTo(member);
    await tester.pumpAndSettle();
    expect((await result).user?.uid, 'owner');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('logout while preparing an assertion prevents resolution and preserves newer routes', (tester) async {
    final context = await open(tester);
    generator.pending = Completer<void>();
    final result = expectLater(challenge(context), cancelled);
    await tester.pumpAndSettle();
    await submit(tester);
    final overlay = showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Other action')),
    );
    await tester.pump();
    auth.switchTo(null);
    await tester.pumpAndSettle();
    generator.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Other action'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(auth.resolver.calls, 0);
    Navigator.pop(context);
    await tester.pumpAndSettle();
    await overlay;
    await result;
  });

  testWidgets('an expired MFA session cannot reuse a resolver; reopening starts afresh', (tester) async {
    final context = await open(tester);
    auth.resolver.error = 'invalid-multi-factor-session';
    final result = expectLater(challenge(context), cancelled);
    await tester.pumpAndSettle();
    await submit(tester);
    await tester.pumpAndSettle();
    expect(find.text(l.ahSignInAgain), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text(l.ahVerify), findsNothing);
    await tester.tap(find.text(l.sheetClose));
    await tester.pumpAndSettle();
    await result;
    auth.resolver = _Resolver(auth, member, [_factors.last]);
    final retry = challenge(context);
    await tester.pumpAndSettle();
    await submit(tester);
    await tester.pumpAndSettle();
    expect((await retry).user?.uid, 'owner');
    expect(generator.ids, ['factor-a', 'factor-c']);
  });

  testWidgets('enrollment expires in place and never reveals the setup key again', (tester) async {
    final context = await open(tester);
    generator.deadline = DateTime.now().add(const Duration(minutes: 1));
    final result = enrollAuthenticator(context, FirebaseAuth.instance.currentUser!);
    await tester.pumpAndSettle();
    expect(secure, [true]);
    await tester.tap(find.text(l.nsAuthenticatorKey));
    await tester.pumpAndSettle();
    expect(find.text('TESTONLY'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.text('TESTONLY'), findsNothing);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text(l.ahSignInAgain), findsOneWidget);
    await tester.tap(find.text(l.sheetClose));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(secure, [true, false]);
    expect(enrollment.enrollments, 0);
  });

  testWidgets('logout invalidates a pending enrollment even after the SDK reports success', (tester) async {
    final context = await open(tester);
    enrollment.pending = Completer<void>();
    final result = enrollAuthenticator(context, FirebaseAuth.instance.currentUser!);
    await tester.pumpAndSettle();
    await submit(tester);
    expect(enrollment.enrollments, 1);
    auth.switchTo(null);
    auth.switchTo(member);
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(secure, [true, false]);
    enrollment.pending!.complete();
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(find.text('Account'), findsOneWidget);
  });

  testWidgets('enrollment stays hidden when opened inactive and remains secure through dismissal', (tester) async {
    final context = await open(tester);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final result = enrollAuthenticator(context, FirebaseAuth.instance.currentUser!);
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byType(TextField), findsNothing);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    await submit(tester);
    expect(secure, [true]);
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(secure, [true, false]);
    expect(find.byType(QrImageView), findsNothing);
  });
}
