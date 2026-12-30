import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/models/app_user.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository.dart';
import 'package:kumaanime/core/auth/services/google_identity.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/registration/google_auth.dart';
import 'nova_capture.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/l10n/generated/app_localizations_id.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/core/ui/ui.dart';

class _Session extends Fake implements AuthRepository {
  @override
  AppUser? session = AppUser(
    uid: 'guest',
    anonymous: true,
    nickname: 'Viewer',
    role: UserRole.guest,
    badges: const [],
    createdAt: DateTime(2020),
    updatedAt: DateTime(2020),
  );
  @override
  Stream<AppUser?> get sessions => Stream.value(session);
  @override
  Stream<AppUser?> watchProfile(String uid) => const Stream.empty();
  @override
  Future<void> signInWithEmailPassword(
    String identifier,
    String password,
  ) async {
    if (identifier == 'mfa-cancel')
      throw FirebaseAuthException(code: 'cancelled-second-factor');
    if (identifier == 'mfa-incompatible')
      throw FirebaseAuthException(code: 'unsupported-second-factor');
    if (identifier != 'fan' || password != 'long-password')
      throw Exception('Invalid');
    session = session!.copyWith(anonymous: false, role: UserRole.member);
  }

  @override
  Future<GoogleOutcome> signInWithGoogle({bool switching = false}) async {
    if (switching) return (step: GoogleStep.link, email: 'reader@example.org');
    return (step: GoogleStep.cancelled, email: null);
  }

  @override
  Future<void> sendPasswordReset(String identifier) async {
    if (identifier != 'test@example.org') throw Exception('Invalid');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  setUp(() async {
    final misc = await Hive.openBox(HiveBox.misc.boxName, bytes: Uint8List(0));
    addTearDown(misc.close);
  });

  Future<AuthProvider> open(WidgetTester tester, {bool chat = false}) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    currentUserSettings = SettingsModal.fromMap({'reduceMotion': true});
    appTheme = AppColors.dark;
    final auth = AuthProvider(_Session());
    addTearDown(auth.dispose);
    await auth.initialize();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('id'),
          theme: AppTheme.build(appTheme),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(body: Text('Nova')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Navigator.push(
      tester.element(find.text('Nova')),
      MaterialPageRoute<bool>(
        builder: (_) => SessionPage(fromChat: chat, startRegistration: chat),
      ),
    );
    await tester.pumpAndSettle();
    return auth;
  }

  testWidgets(
    'signup is progressive, legal text is accessible, and unverified email never implies an existing account',
    (tester) async {
      final l = AppLocalizationsId();
      final auth = await open(tester);
      await tester.ensureVisible(find.text(l.loginToRegister));
      await tester.tap(find.text(l.loginToRegister));
      await tester.pumpAndSettle();
      expect(find.byType(NChatWelcome), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text(l.aiPrivacy));
      await tester.pumpAndSettle();
      expect(find.byType(NovaPolicyReader), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.nchatGetStarted));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text(l.nrEnterEmail), findsOneWidget);
      expect(find.text(l.loginPasswordLabel), findsNothing);
      await tester.enterText(find.byType(TextField), 'not-an-email');
      await tester.pump();
      expect(find.text(l.loginErrorInvalidEmail), findsOneWidget);
      expect(
        tester
            .widget<NChatRegistrationButton>(
              find.byType(NChatRegistrationButton),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'viewer@example.org');
      await tester.pump();
      expect(
        tester
            .widget<NChatRegistrationButton>(
              find.byType(NChatRegistrationButton),
            )
            .onPressed,
        isNotNull,
      );
      await tester.ensureVisible(find.text(l.nrExisting));
      await tester.tap(find.text(l.nrExisting));
      await tester.pumpAndSettle();
      expect(find.text(l.nrAlreadyLinked), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'viewer@example.org',
      );
      expect(auth.isAnonymous, isTrue);
    },
  );

  testWidgets(
    'guest Chat CTA enters the same email step and back returns without a new account',
    (tester) async {
      final auth = await open(tester, chat: true);
      expect(find.text(AppLocalizationsId().nrEnterEmail), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SessionPage), findsNothing);
      expect(auth.user?.uid, 'guest');
    },
  );

  testWidgets(
    'cancelled or unsupported MFA remains signed out and permits a new login attempt',
    (tester) async {
      final l = AppLocalizationsId();
      final auth = await open(tester);
      await tester.enterText(find.byType(TextField).last, 'long-password');
      for (final (username, message) in [
        ('mfa-cancel', l.nsAuthenticatorCancelled),
        ('mfa-incompatible', l.nsAuthenticatorUnavailable),
      ]) {
        await tester.enterText(find.byType(TextField).first, username);
        await tester.ensureVisible(find.text(l.loginSubmit));
        await tester.tap(find.text(l.loginSubmit));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        expect(auth.isLoggedIn, isFalse);
      }
      await tester.enterText(find.byType(TextField).first, 'fan');
      await tester.ensureVisible(find.text(l.loginSubmit));
      await tester.tap(find.text(l.loginSubmit));
      await tester.pumpAndSettle();
      expect(auth.isLoggedIn, isTrue);
      expect(find.byType(SessionPage), findsNothing);
    },
  );

  testWidgets('Google cancellation, switching and existing email keep the guest until prior ownership is proven', (tester) async {
    final loc = AppLocalizationsId();
    final auth = await open(tester);
    await tester.ensureVisible(find.text(loc.nrGoogleContinue));
    final google = find.byType(NovaGoogleSignInButton);
    final image = tester.widget<Image>(find.descendant(of: google, matching: find.byType(Image)));
    await tester.runAsync(() => precacheImage(image.image, tester.element(google)));
    await tester.pumpAndSettle();
    await captureNova(tester, 'nova-google-login');
    await tester.tap(find.text(loc.nrGoogleContinue));
    await tester.pumpAndSettle();
    expect(auth.isBusy, isFalse);
    expect(find.text(loc.loginErrorGeneric), findsNothing);
    await tester.ensureVisible(find.text(loc.nrGoogleSwitch));
    await tester.tap(find.text(loc.nrGoogleSwitch));
    await tester.pumpAndSettle();
    expect(find.text(loc.nrGoogleConflict), findsOneWidget);
    await tester.tap(find.text(loc.loginToLogin).last);
    await tester.pumpAndSettle();
    expect(auth.isAnonymous, isTrue);
    expect(find.text('reader@example.org'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, isEmpty);
    await tester.ensureVisible(find.text(loc.loginToRegister));
    await tester.tap(find.text(loc.loginToRegister));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.nchatGetStarted));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(loc.nrGoogleContinue));
    await tester.tap(find.text(loc.nrGoogleContinue));
    await tester.pumpAndSettle();
    expect(find.text(loc.nrGoogleSwitch), findsOneWidget);
    expect(auth.isAnonymous, isTrue);
  });

  testWidgets('guest can dismiss login without credentials', (tester) async {
    final auth = await open(tester);
    final guest = find.text('Lanjut sebagai Tamu');
    await tester.ensureVisible(guest);
    await tester.tap(guest);
    await tester.pumpAndSettle();
    expect(find.byType(SessionPage), findsNothing);
    expect(auth.isAnonymous, isTrue);
  });

  testWidgets('empty form stays open and a valid username returns to the app', (
    tester,
  ) async {
    final auth = await open(tester);
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('Mohon isi semua kolom yang diperlukan.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'fan');
    await tester.enterText(find.byType(TextField).last, 'long-password');
    await tester.ensureVisible(find.text('Masuk'));
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();
    expect(auth.isLoggedIn, isTrue);
    expect(find.byType(SessionPage), findsNothing);
  });

  testWidgets('recovery does not sign in and clears credentials on return', (
    tester,
  ) async {
    final auth = await open(tester);
    await tester.enterText(find.byType(TextField).last, 'do-not-retain');
    await tester.tap(find.text('Lupa kata sandi?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'test@example.org');
    await tester.pump();
    await tester.ensureVisible(find.text('Kirim tautan reset'));
    await tester.tap(find.text('Kirim tautan reset'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jika email terdaftar'), findsOneWidget);
    expect(auth.isAnonymous, isTrue);
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      isEmpty,
    );
  });
}
