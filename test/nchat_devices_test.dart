import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/devices_page.dart';
import 'package:kumaanime/features/nchat/settings/security/session_registry.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  final row = {
    'handle': 'device-a',
    'model': 'Pixel 8',
    'name': '',
    'os': 'Android 16',
    'platform': 'android',
    'signedIn': 1750000000000,
    'lastActive': 1750000005000,
    'trusted': true,
    'current': true,
    'version': '5.0.0',
  };
  final remote = {
    ...row,
    'handle': 'device-b',
    'name': 'Tablet',
    'current': false,
  };
  NChatSessionRegistry registry(List<Object> rows) =>
      NChatSessionRegistry.parse({
        'rows': rows,
        'alerts': true,
        'activity': [],
      });

  test('a missing current device, duplicate handles and malformed dates are not successful device lists', () {
    for (final rows in <List<Object>>[
      [],
      [remote],
      [
        row,
        {...remote, 'current': true},
      ],
      [
        row,
        {...remote, 'handle': 'device-a'},
      ],
      [
        {...row, 'lastActive': 'unparseable'},
      ],
      [
        {...row, 'signedIn': 9999999999999999},
      ],
    ]) {
      expect(
        () => registry(rows),
        throwsA(
          isA<NovaMemberException>().having(
            (error) => error.message,
            'reason',
            'invalid_response',
          ),
        ),
      );
    }
  });

  for (final locale in [const Locale('id'), const Locale('en')]) {
    final loc = lookupAppLocalizations(locale);
    test(
      'contextual messages distinguish recovery paths without disclosing server diagnostics in $locale',
      () {
        for (final (error, text) in <(Object, String)>[
          (const SocketException('address'), loc.loginErrorNetwork),
          (TimeoutException('address'), loc.novaRequestTimeout),
          (
            const NovaMemberException('unauthenticated', 'session_revoked'),
            loc.ahSignInAgain,
          ),
          (
            const NovaMemberException('permission-denied', 'private'),
            loc.novaAccessDenied,
          ),
          (
            const NovaMemberException('invalid-argument', 'invalid_data'),
            loc.novaValidationFailed,
          ),
          (
            const NovaMemberException('not-found', 'unknown_endpoint'),
            loc.novaMissingEndpoint,
          ),
          (
            const NovaMemberException('not-found', 'device_missing'),
            loc.ahDeviceMissing,
          ),
          (
            const NovaMemberException('not-found', 'post_missing'),
            loc.novaResourceMissing,
          ),
          (
            const NovaMemberException('internal', 'invalid_response'),
            loc.novaInvalidResponse,
          ),
          (
            const NovaMemberException('internal', 'db_path'),
            loc.novaServiceUnavailable,
          ),
          (
            const NovaMemberException('aborted', 'write_conflict'),
            loc.caConflict,
          ),
        ]) {
          expect(novaErrorText(loc, error), text);
        }
      },
    );
    testWidgets(
      'current device and named remote fit at large scale in $locale',
      (tester) async {
        await tester.runAsync(loadNovaFonts);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(375, 812);
        addTearDown(tester.view.reset);
        final view = registry([row, remote]);
        var tapped = false;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: AppTheme.build(
              locale.languageCode == 'id' ? AppColors.dark : AppColors.light,
            ),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(375, 812),
                disableAnimations: true,
                textScaler: TextScaler.linear(1.6),
              ),
              child: Scaffold(
                body: ListView(
                  children: [
                    NChatDeviceTile(
                      session: view.current,
                      onTap: () => tapped = true,
                    ),
                    NChatSessionCard(session: view.others.single),
                    NovaSyncIndicator(
                      syncing: false,
                      error: TimeoutException('address'),
                      onRetry: () => tapped = false,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(loc.ahCurrent), findsOneWidget);
        expect(find.textContaining(loc.ahLogin), findsOneWidget);
        await tester.tap(find.text('Pixel 8'));
        expect(tapped, isTrue);
        await tester.ensureVisible(find.byTooltip(loc.retry));
        await tester.tap(find.byTooltip(loc.retry));
        expect(tapped, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
