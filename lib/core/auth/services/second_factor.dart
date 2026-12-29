import 'package:firebase_auth/firebase_auth.dart';

typedef VerifySecondFactor = Future<UserCredential?> Function(
  MultiFactorResolver resolver,
);

/// Firebase owns enrollment, challenges and validation. Only continue with the
/// result it issued for the original sign-in or reauthentication attempt.
Future<UserCredential> withSecondFactor(
  Future<UserCredential> Function() authenticate,
  VerifySecondFactor verify,
) async {
  try {
    return await authenticate();
  } on FirebaseAuthMultiFactorException catch (error) {
    final resolver = error.resolver;
    if (!resolver.hints.any((factor) => factor is TotpMultiFactorInfo)) {
      throw FirebaseAuthException(code: 'unsupported-second-factor');
    }
    final credential = await verify(resolver);
    if (credential == null)
      throw FirebaseAuthException(code: 'cancelled-second-factor');
    return credential;
  }
}
