import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/totp.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'nova_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  testWidgets('enrollment hides the key and clears codes on background and platform errors', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    const locale = Locale('en');
    final l = lookupAppLocalizations(locale);
    const manual = 'JBSWY3DPEHPK3PXP';
    const uri = 'otpauth://totp/Nova:account%40example.test?secret=$manual&issuer=Nova&digits=8';
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(AppColors.light),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: const Scaffold(body: SizedBox.shrink()),
    ));
    await tester.pumpAndSettle();
    final closed = showDialog<bool>(
      context: tester.element(find.byType(Scaffold)),
      builder: (_) => AuthenticatorPrompt<bool>(
        uri: uri,
        manualKey: manual,
        digits: 8,
        verify: (code) async {
          expect(code, '01234567');
          throw PlatformException(code: 'unavailable');
        },
      ),
    );
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    final qr = find.byType(QrImageView);
    expect(qr, findsOneWidget);
    await captureNova(tester, 'account-authenticator-375');
    tester.view.physicalSize = const Size(300, 640);
    await tester.pumpAndSettle();
    final painted = find.descendant(of: qr, matching: find.byType(CustomPaint));
    final bounds = tester.getSize(painted);
    expect(bounds.width, bounds.height);
    expect(bounds.width, greaterThan(100));
    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.nsAuthenticatorKey));
    await tester.pumpAndSettle();
    expect(find.text(manual), findsOneWidget);
    expect(qr, findsNothing);
    await tester.enterText(input, '012345');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(input, findsNothing);
    expect(find.text(manual), findsNothing);
    expect(qr, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(qr, findsOneWidget);
    expect(find.text(manual), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.enterText(input, '01234567');
    await tester.pump();
    await tester.tap(find.text(l.ahVerify));
    await tester.pumpAndSettle();
    expect(find.text(l.nsAuthenticatorUnavailable), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.tap(find.text(l.ncCancel));
    await tester.pumpAndSettle();
    expect(await closed, isNull);
  });

  testWidgets(
    'rejects incomplete input, clears invalid codes and admits only one submission at a time',
    (tester) async {
      const locale = Locale('id');
      final l = lookupAppLocalizations(locale);
      final pending = Completer<bool>();
      final calls = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.dark),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      await tester.pumpAndSettle();
      final closed = showDialog<bool>(
        context: tester.element(find.byType(Scaffold)),
        builder: (_) => AuthenticatorPrompt<bool>(
          verify: (code) async {
            calls.add(code);
            if (calls.length == 1)
              throw FirebaseAuthException(code: 'invalid-verification-code');
            return pending.future;
          },
        ),
      );
      await tester.pumpAndSettle();
      final input = find.byType(TextField);
      await tester.enterText(input, 'a12 3');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(input, '012345');
      await tester.pump();
      await tester.tap(find.text(l.ahVerify));
      await tester.pumpAndSettle();
      expect(find.text(l.nsAuthenticatorInvalid), findsOneWidget);
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.enterText(input, '123456');
      await tester.pump();
      await tester.tap(find.text(l.ahVerify));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(calls, ['012345', '123456']);
      pending.complete(true);
      await tester.pumpAndSettle();
      expect(await closed, isTrue);
    },
  );
}
