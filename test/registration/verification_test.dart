import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/registration/verification.dart';

void main() {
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
