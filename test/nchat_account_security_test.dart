import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart'
    show InternalUserInfo;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/repositories/auth_repository_impl.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/security_page.dart';
import 'package:kumaanime/features/nchat/settings/security/verification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'nova_capture.dart';

const _email = 'security@example.test';

class _PasswordAccount extends MockFirebaseApp {
  @override
  Future<List<CoreInitializeResponse>> initializeCore() async {
    final apps = await super.initializeCore();
    final user = InternalUserInfo(
      uid: 'security-owner',
      email: _email,
      isAnonymous: false,
      isEmailVerified: false,
    );
    apps.single.pluginConstants['plugins.flutter.io/firebase_auth'] = {
      'APP_CURRENT_USER': [
        user.encode(),
        [
          {
            'uid': _email,
            'email': _email,
            'providerId': 'password',
            'isAnonymous': false,
            'isEmailVerified': false,
          },
        ],
      ],
    };
    return apps;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final initialized = FirebaseBootstrap.initialized;
  final l = lookupAppLocalizations(const Locale('en'));
  setUpAll(() async {
    await loadNovaFonts();
    TestFirebaseCoreHostApi.setUp(_PasswordAccount());
    await Firebase.initializeApp();
    FirebaseBootstrap.initialized = true;
  });
  tearDownAll(() {
    FirebaseBootstrap.initialized = initialized;
    TestFirebaseCoreHostApi.setUp(null);
  });

  Future<void> open(WidgetTester tester, {bool landscape = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = landscape ? const Size(812, 375) : const Size(375, 812);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(AuthRepositoryImpl(
          UserRepository(),
          verifySecondFactor: (_) => throw StateError('unexpected reauthentication'),
        )),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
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
            child: AppNotificationHost(child: child!),
          ),
          home: const NChatSecurityPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final control = find.text(label).last;
    await tester.ensureVisible(control);
    await tester.pump();
    await tester.tap(control);
    // The page keeps an indeterminate progress bar behind each modal.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  testWidgets('recovery targets the signed-in email; password change rejects weak, mismatched and reused secrets', (tester) async {
    await open(tester);
    expect(find.text(l.ahVerifyEmail), findsOneWidget);
    expect(find.text(_email), findsOneWidget);
    await tap(tester, l.ahRecovery);
    expect(find.text(l.ahRecoveryBody(_email)), findsOneWidget);
    expect(find.text(l.ahEmailLink), findsOneWidget);
    await tap(tester, l.ncCancel);
    await tap(tester, l.ahPassword);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    for (final field in tester.widgetList<TextField>(fields)) {
      expect(field.obscureText, isTrue);
      expect(field.enableSuggestions, isFalse);
    }
    await tap(tester, l.ncSave);
    expect(find.text(l.loginErrorEmptyFields), findsOneWidget);
    await tester.enterText(fields.at(0), 'Current-123');
    await tester.enterText(fields.at(1), 'short');
    await tap(tester, l.ncSave);
    expect(find.text(l.loginErrorWeakPassword), findsOneWidget);
    await tester.enterText(fields.at(1), 'New-password-123');
    await tester.enterText(fields.at(2), 'New-password-124');
    await tap(tester, l.ncSave);
    expect(find.text(l.loginErrorPasswordMismatch), findsOneWidget);
    await tester.enterText(fields.at(1), 'Current-123');
    await tester.enterText(fields.at(2), 'Current-123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text(l.ahSamePassword), findsOneWidget);
    await tap(tester, l.ncCancel);
    expect(fields, findsNothing);
    await tap(tester, l.ahPassword);
    expect(tester.widget<TextField>(fields.first).controller!.text, isEmpty);
  });

  testWidgets('export requires reauthentication and deletion additionally requires acknowledgement', (tester) async {
    await open(tester, landscape: true);
    expect(await verifyIdentity(tester.element(find.byType(Scaffold)), 'other', l.ahExport), isFalse);
    expect(find.byType(TextField), findsNothing);
    await tap(tester, l.ahExport);
    expect(find.text(l.ahExportBody), findsOneWidget);
    await tap(tester, l.ahExport);
    expect(find.text(l.ahVerifyPassword), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tap(tester, l.ncCancel);
    await tap(tester, l.ncDeleteAccount);
    expect(find.text(l.ahDeleteBody(_email)), findsOneWidget);
    await tester.ensureVisible(find.text(l.ncDeleteAccount).last);
    await tester.pump();
    await captureNova(tester, 'account-delete-landscape');
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
    await tap(tester, l.ncDeleteAccount);
    expect(find.byType(TextField), findsNothing);
    expect(find.text(l.ahPermanent), findsOneWidget);
    AppNotification.dismiss();
    await tester.pump(const Duration(milliseconds: 400));
    await tap(tester, l.ncDeleteAccount);
    await tap(tester, l.ahPermanent);
    await tap(tester, l.ncDeleteAccount);
    expect(find.text(l.ahVerifyPassword), findsOneWidget);
    await tap(tester, l.ahVerify);
    expect(find.text(l.loginErrorEmptyFields), findsOneWidget);
    await tap(tester, l.ncCancel);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
