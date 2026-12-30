import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/registration/verification.dart';
import 'package:kumaanime/features/registration/email_verification.dart';

void main() {
  test('only Nova HTTPS actions accept one exact, fragment-only credential', () {
    final token = 'a' * 43;
    const host = 'https://nova.axiomcreative.xyz';
    for (final (path, kind) in [('verify-email', NovaAccountLink.verify), ('reset-password', NovaAccountLink.reset)]) {
      final link = '$host/$path#token=$token';
      expect(parseAccountLink(Uri.parse(link)), (kind: kind, token: token));
      for (final invalid in [
        link.replaceFirst('https:', 'http:'), link.replaceFirst('https://', 'https://user@'),
        link.replaceFirst(host, '$host.invalid'), link.replaceFirst(host, '$host:8443'),
        link.replaceFirst(path, '$path/'), link.replaceFirst('#', '?'), '$link&token=$token',
        '$link=', '$host/$path?next=other#token=$token', '$host/$path#token=short',
      ]) {
        expect(parseAccountLink(Uri.parse(invalid)), isNull);
      }
    }
  });

  test('server countdown survives the envelope but provider text never reaches the form', () {
    final throttled = registrationError(
      const NovaMemberException('resource-exhausted', 'too_many_requests', {
        'retryAfter': 48,
      }),
    );
    expect((throttled.code, throttled.retryAfter), ('too-many-requests', 48));
    final unknown = registrationError(
      const NovaMemberException('internal', 'private_provider_failure'),
    );
    expect(unknown.code, 'unavailable');
    for (final (reason, code) in [
      ('verification_required', 'verification-required'),
      ('invalid_code', 'invalid-code'),
      ('expired', 'expired'),
      ('email_already_in_use', 'email-already-in-use'),
    ]) {
      expect(
        registrationError(NovaMemberException('failed-precondition', reason))
            .code,
        code,
      );
    }
  });

  test(
    'partial, whitespace and overlong OTP input cannot touch any session',
    () async {
      const verification = RegistrationVerification();
      for (final value in ['', '01234', '001 23', '0123456']) {
        await expectLater(
          verification.verify('reader@example.test', value),
          throwsA(
            isA<RegistrationFailure>().having(
              (e) => e.code,
              'code',
              'invalid-code',
            ),
          ),
        );
      }
    },
  );
}
