import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/features/registration/recovery.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/l10n/generated/app_localizations_en.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../nova_capture.dart';

class _Auth extends Fake with ChangeNotifier implements AuthProvider {
  final requests = <String>[];
  @override
  String? errorCode;
  @override
  bool get isBusy => false;
  @override
  bool get isRestoring => false;

  @override
  Future<bool> sendPasswordReset(String identifier) async {
    requests.add(identifier);
    return errorCode == null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  final loc = AppLocalizationsEn();
  final token = 'a' * 43;
  const address = 'nova@example.org';
  const password = 'A Nova passphrase!';

  setUp(() {
    currentUserSettings = SettingsModal.fromMap({'reduceMotion': true});
    appTheme = AppColors.light;
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('en'),
        theme: AppTheme.build(appTheme),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final button = find.text(text);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  NChatRegistrationButton primary(WidgetTester tester) =>
      tester.widget(find.byType(NChatRegistrationButton));

  testWidgets('invalid input, offline retry and unknown address stay private', (
    tester,
  ) async {
    final auth = _Auth()..errorCode = 'network-request-failed';
    addTearDown(auth.dispose);
    await show(
      tester,
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: NovaPasswordRecoveryView(
          initialEmail: 'bad..address@example.org',
          onLogin: () => fail('unexpected navigation'),
        ),
      ),
    );
    expect(find.text(loc.loginErrorInvalidEmail), findsOneWidget);
    expect(primary(tester).onPressed, isNull);
    expect(find.text(loc.nrGoogleRecovery), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Nova@example.org ');
    await tester.pump();
    await tap(tester, loc.sessionSendReset);
    expect(find.text(loc.loginErrorNetwork), findsOneWidget);
    expect(find.text(loc.loginResetSent), findsNothing);
    auth.errorCode = 'user-not-found';
    await tap(tester, loc.sessionSendReset);
    expect(auth.requests, [address, address]);
    expect(find.text(loc.loginResetSent), findsOneWidget);
    expect(find.text(loc.loginErrorUserNotFound), findsNothing);
    expect(find.textContaining('Send again in'), findsOneWidget);
    await tap(tester, loc.nrChangeEmail);
    await tester.enterText(find.byType(TextField), address);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(auth.requests, [address, address]);
    await tester.enterText(find.byType(TextField), 'different@example.org');
    await tester.pump();
    expect(primary(tester).onPressed, isNotNull);
    auth.errorCode = null;
    await tap(tester, loc.sessionSendReset);
    expect(find.text(loc.loginResetSent), findsOneWidget);
    expect(find.text('different@example.org'), findsOneWidget);
    expect(find.text(loc.nrResetInstructions), findsOneWidget);
    await captureNova(tester, 'nova-forgot-sent');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'mail app unavailable leaves inbox instructions and login usable',
    (tester) async {
      const channel = MethodChannel('nova/auth');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openMail');
        expect(call.arguments, isNull);
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var returned = false;
      await show(
        tester,
        ChangeNotifierProvider<AuthProvider>(
          create: (_) => _Auth(),
          child: NovaPasswordRecoveryView(
            initialEmail: address,
            onLogin: () => returned = true,
          ),
        ),
      );
      await tap(tester, loc.sessionSendReset);
      await tap(tester, loc.nrOpenMail);
      expect(find.text(loc.nrMailUnavailable), findsOneWidget);
      expect(find.text(loc.nrResetInstructions), findsOneWidget);
      await tap(tester, loc.loginToLogin);
      expect(returned, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('password reset requires matching input and submits only once', (
    tester,
  ) async {
    final pending = Completer<void>();
    var requests = 0;
    var returned = false;
    await show(
      tester,
      NovaResetPasswordPage(
        token: token,
        onLogin: () => returned = true,
        resetPassword: (received, value) {
          expect(received, token);
          expect(value, password);
          requests++;
          return pending.future;
        },
      ),
    );
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.first).obscureText, isTrue);
    await tester.tap(
      find.descendant(
        of: find.byType(AppTextField).first,
        matching: find.byType(AppIconButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(fields.first).obscureText, isFalse);
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    await tester.enterText(fields.first, 'short');
    await tester.enterText(fields.last, 'short');
    await tester.pumpAndSettle();
    expect(find.text(loc.passwordStrengthLabel), findsOneWidget);
    expect(primary(tester).onPressed, isNull);
    await tester.enterText(fields.first, password);
    await tester.pumpAndSettle();
    expect(find.text(loc.loginErrorPasswordMismatch), findsOneWidget);
    expect(primary(tester).onPressed, isNull);
    await tester.enterText(fields.last, password);
    await tester.pumpAndSettle();
    await captureNova(tester, 'nova-password-reset');
    final submit = primary(tester).onPressed!;
    submit();
    submit();
    await tester.pump();
    expect(requests, 1);
    expect(primary(tester).loading, isTrue);
    expect(primary(tester).onPressed, isNull);
    pending.complete();
    await tester.pumpAndSettle();
    expect(fields, findsNothing);
    expect(find.text(loc.nrPasswordUpdated), findsOneWidget);
    expect(find.text(loc.nrResetSignIn), findsOneWidget);
    expect(returned, isFalse);
    await tap(tester, loc.loginToLogin);
    expect(returned, isTrue);
  });

  testWidgets(
    'network failure allows retry but expired links retire the form',
    (tester) async {
      var code = 'network-request-failed';
      await show(
        tester,
        NovaResetPasswordPage(
          token: token,
          onLogin: () => fail('unexpected navigation'),
          resetPassword: (_, _) async =>
              throw FirebaseAuthException(code: code),
        ),
      );
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, password);
      await tester.enterText(fields.last, password);
      await tester.pumpAndSettle();
      await tap(tester, loc.ahPassword);
      expect(find.text(loc.loginErrorNetwork), findsOneWidget);
      expect(primary(tester).onPressed, isNotNull);
      code = 'expired';
      await tap(tester, loc.ahPassword);
      expect(fields, findsNothing);
      expect(find.text(loc.nrResetExpired), findsOneWidget);
      expect(find.text(loc.nrPasswordUpdated), findsNothing);
      expect(find.text(loc.loginToLogin), findsOneWidget);
    },
  );
}
