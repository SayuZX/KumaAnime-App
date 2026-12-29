import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/totp.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
