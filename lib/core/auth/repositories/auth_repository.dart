import '../models/app_user.dart';
import '../services/google_identity.dart';

abstract interface class AuthRepository {
  /// Firebase identities, before any profile or authorization data is loaded.
  AppUser? get session;
  Stream<AppUser?> get sessions;
  Stream<AppUser?> watchProfile(String uid);
  Future<AppUser?> loadProfile(String uid);

  Future<void> signInAnonymously();
  Future<GoogleOutcome> signInWithGoogle({bool switching = false});
  Future<void> registerWithEmailPassword(
    String email,
    String password,
    String nickname, {
    String? username,
  });
  Future<void> signInWithEmailPassword(String identifier, String password);
  Future<void> sendPasswordReset(String identifier);
  Future<void> signOut();
}
