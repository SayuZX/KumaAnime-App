import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/notifications/pushNotificationService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/features/registration/checkpoint.dart';
import 'package:kumaanime/features/registration/verification.dart';

import '../models/app_user.dart';
import '../models/user_role.dart';
import '../services/google_identity.dart';
import '../services/nova_auth_api.dart';
import '../services/session_tokens.dart';
import '../services/password_policy.dart';
import '../services/second_factor.dart';
import '../services/username_policy.dart';
import 'auth_repository.dart';
import 'user_repository.dart';

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl(
    this._users, {
    required VerifySecondFactor verifySecondFactor,
  }) : _verifySecondFactor = verifySecondFactor;

  final VerifySecondFactor _verifySecondFactor;

  final UserRepository _users;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  bool _changingCredentials = false;
  AppUser? _cachedIdentity;
  final _guestCreates = <String, Future<void>>{};

  @override
  AppUser? get session => _identity(_auth.currentUser);

  @override
  Stream<AppUser?> get sessions => _auth
      .userChanges()
      .map(_identity)
      .distinct((a, b) => a?.uid == b?.uid && a?.anonymous == b?.anonymous);

  AppUser? _identity(User? user) {
    if (user == null) return _cachedIdentity = null;
    final uid = user.uid;
    final guest = user.isAnonymous;
    final cached = _cachedIdentity;
    if (cached != null &&
        cached.uid == uid &&
        cached.anonymous == guest &&
        cached.email == user.email &&
        cached.avatar == user.photoURL &&
        (user.displayName == null || user.displayName == cached.displayName)) {
      return cached;
    }
    final display = user.displayName?.trim() ?? '';
    final name = display.isNotEmpty
        ? display
        : 'Otaku-${uid.substring(0, uid.length < 4 ? uid.length : 4)}';
    final now = DateTime.now();
    return _cachedIdentity = AppUser(
      uid: uid,
      anonymous: guest,
      nickname: name,
      displayName: name,
      email: user.email,
      avatar: user.photoURL,
      provider: guest
          ? 'anonymous'
          : user.providerData.any((p) => p.providerId == 'google.com')
          ? 'google.com'
          : 'password',
      role: guest ? UserRole.guest : UserRole.member,
      rawRole: guest ? UserDefaults.roleGuest : UserDefaults.roleMember,
      edition: guest ? UserDefaults.editionGuest : UserDefaults.editionMember,
      badges: const [],
      createdAt: user.metadata.creationTime ?? now,
      updatedAt: now,
    );
  }

  @override
  Stream<AppUser?> watchProfile(String uid) {
    var first = true;
    return _users.watchUser(uid).map((profile) {
      final user = _auth.currentUser;
      if (first && user != null && user.uid == uid) {
        first = false;
        if (profile != null) unawaited(_users.touchActive(uid));
        // The previous process may have exited before saving the profile.
        if (user.isAnonymous && profile == null) {
          unawaited(_restoreGuest(user.uid));
        } else if (!_changingCredentials &&
            !user.isAnonymous &&
            (profile == null || profile.anonymous)) {
          unawaited(_syncMember(user));
        }
      }
      return profile;
    });
  }

  Future<void> _ensureGuest(String uid) => _guestCreates.putIfAbsent(
    uid,
    () => _users.ensureGuest(uid).whenComplete(() {
      _guestCreates.remove(uid);
    }),
  );

  Future<void> _restoreGuest(String uid) async {
    try {
      await _ensureGuest(uid);
    } on FirebaseException catch (error) {
      Logs.app.log('[AUTH] guest sync unavailable: ${error.code}');
    }
  }

  @override
  Future<AppUser?> loadProfile(String uid) => _users.getUser(uid);

  @override
  Future<void> signInAnonymously() async {
    if (_auth.currentUser != null) return;
    final guest = (await _auth.signInAnonymously().timeout(const Duration(seconds: 15))).user;
    if (guest != null && guest.isAnonymous) {
      await _ensureGuest(guest.uid).timeout(const Duration(seconds: 5));
    }
  }

  Future<String> _email(String identifier) async {
    final value = identifier.trim();
    if (value.isEmpty) throw FirebaseAuthException(code: 'invalid-email');
    if (value.indexOf('@') > 0) return value;
    final handle = value.startsWith('@') ? value.substring(1) : value;
    try {
      if (_auth.currentUser == null) await signInAnonymously();
      final email = await _users.emailForUsername(handle);
      if (email != null) return email;
    } on FirebaseException {
      throw FirebaseAuthException(code: 'username-lookup-failed');
    }
    throw FirebaseAuthException(code: 'username-not-found');
  }

  @override
  Future<void> sendPasswordReset(String identifier) =>
      NovaAuthApi.forgotPassword(identifier);

  @override
  Future<GoogleOutcome> signInWithGoogle({bool switching = false}) async {
    final idToken = await pickGoogleToken(switching: switching);
    if (idToken == null) return (step: GoogleStep.cancelled, email: null);
    if (_auth.currentUser == null) await signInAnonymously();
    final guest = _auth.currentUser;
    if (guest == null || !guest.isAnonymous) {
      throw FirebaseAuthException(code: 'no-current-user');
    }
    _changingCredentials = true;
    try {
      final response = await NovaAuthApi.google(guest, idToken);
      if (response case {'status': 'verify' || 'link', 'email': String email}) {
        return (
          step: response['status'] == 'verify' ? GoogleStep.verify : GoogleStep.link,
          email: email,
        );
      }
      if (response case {'status': 'ready', 'uid': String uid, 'needsProfile': bool setup}) {
        // Only redeem the credential after Nova has matched or explicitly bound
        // its subject. Using the Firebase IdP flow here preserves MFA enrollment.
        final result = await withSecondFactor(
          () => _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken)),
          _verifySecondFactor,
        );
        final user = _requireCurrent(result);
        if (user.uid != uid || !user.providerData.any((p) => p.providerId == 'google.com')) {
          await NChatSessionClient.instance.signOut(user.uid);
          throw FirebaseAuthException(code: 'google-mismatch');
        }
        await const RegistrationCheckpoints().clearChallenge(guest.uid);
        _requireCurrent(result);
        return (step: setup ? GoogleStep.profile : GoogleStep.signedIn, email: null);
      }
      throw FirebaseAuthException(code: 'google-unavailable');
    } finally {
      _changingCredentials = false;
    }
  }

  @override
  Future<void> signInWithEmailPassword(
    String identifier,
    String password,
  ) async {
    final email = await _email(identifier);
    _changingCredentials = true;
    try {
      final result = await withSecondFactor(
        () =>
            _auth.signInWithEmailAndPassword(email: email, password: password),
        _verifySecondFactor,
      );
      final user = _requireCurrent(result);
      await _syncMember(user);
      _requireCurrent(result);
    } finally {
      _changingCredentials = false;
    }
  }

  User _requireCurrent(UserCredential result) {
    final user = result.user;
    if (user == null ||
        user.isAnonymous ||
        user.uid != _auth.currentUser?.uid ||
        _auth.currentUser?.isAnonymous != false) {
      throw FirebaseAuthException(code: 'no-current-user');
    }
    return user;
  }

  @override
  Future<void> registerWithEmailPassword(
    String email,
    String password,
    String nickname, {
    String? username,
  }) async {
    final mail = email.trim();
    final name = DisplayNamePolicy.sanitize(nickname);
    final handle = UsernamePolicy.normalize(username ?? '');
    if (!DisplayNamePolicy.validate(name).ok) {
      throw FirebaseAuthException(code: 'invalid-display-name');
    }
    if (username != null && !UsernamePolicy.validateFormat(handle).ok) {
      throw FirebaseAuthException(code: 'invalid-username');
    }
    if (password.length < PasswordPolicy.minLength) {
      throw FirebaseAuthException(code: 'weak-password');
    }
    final guest = _auth.currentUser;
    if (guest == null || !guest.isAnonymous) {
      throw FirebaseAuthException(code: 'no-current-user');
    }

    // Reserve before linking. Losing the transaction must not create a member
    // account that the registration form would then ask to register again.
    var reserved = false;
    if (handle.isNotEmpty) {
      try {
        final claim = await _users.claimUsername(handle, guest.uid);
        if (claim == UsernameClaim.taken) {
          throw FirebaseAuthException(code: 'username-already-in-use');
        }
        reserved = claim == UsernameClaim.acquired;
      } on FirebaseAuthException {
        rethrow;
      } on FirebaseException {
        throw FirebaseAuthException(code: 'username-lookup-failed');
      }
    }

    _changingCredentials = true;
    try {
      final UserCredential result;
      try {
        if (_auth.currentUser?.uid != guest.uid ||
            _auth.currentUser?.isAnonymous != true) {
          throw FirebaseAuthException(code: 'no-current-user');
        }
        result = await guest.linkWithCredential(
          EmailAuthProvider.credential(email: mail, password: password),
        ).timeout(const Duration(seconds: 30));
      } on FirebaseAuthException catch (error) {
        // An interrupted link may already have committed. Keep its claim for
        // recovery until we know that Firebase definitely rejected the link.
        if (reserved &&
            const {
              'email-already-in-use',
              'credential-already-in-use',
              'invalid-email',
              'weak-password',
            }.contains(error.code) &&
            _auth.currentUser?.uid == guest.uid &&
            _auth.currentUser?.isAnonymous == true) {
          await _users.releaseUsername(handle, guest.uid);
        }
        rethrow;
      }
      final user = _requireCurrent(result);
      await SessionTokens.read(user, refresh: true);
      _requireCurrent(result);
      await _syncMember(user, name: name, requested: handle, linked: true);
      _requireCurrent(result);
      try {
        await user.updateDisplayName(name).timeout(const Duration(seconds: 10));
      } on FirebaseAuthException catch (error) {
        Logs.app.log('[AUTH] display name sync failed: ${error.code}');
      }
    } finally {
      _changingCredentials = false;
    }
  }

  Future<String> _assignUsername(User user, String requested) async {
    final preferred = requested.isEmpty
        ? UsernamePolicy.fallbackFrom(user.email ?? '', user.uid)
        : requested;
    final fallback = UsernamePolicy.fallbackFrom('', user.uid);
    for (final candidate in {
      preferred,
      fallback,
      '${fallback}1',
      '${fallback}2',
    }) {
      if (await _users.claimUsername(candidate, user.uid) !=
          UsernameClaim.taken) {
        return candidate;
      }
    }
    // Keep the account usable by email; never publish an unreserved username.
    return '';
  }

  Future<void> _syncMember(
    User user, {
    String? name,
    String requested = '',
    bool linked = false,
  }) async {
    final uid = user.uid;
    try {
      final existing = await _users.getUser(uid);
      if (_auth.currentUser?.uid != uid) return;
      if (existing == null) await _users.ensureGuest(uid);
      if (!linked &&
          existing?.anonymous == true &&
          await const RegistrationCheckpoints().repairLinkedProfile(
            user,
            _users,
          )) {
        return;
      }
      final previous = existing?.username ?? '';
      if (existing?.anonymous == false && previous.isNotEmpty) {
        unawaited(_users.reserveUsername(previous, uid));
        return;
      }
      final handle = linked && requested.isNotEmpty
          ? requested
          : await _assignUsername(
              user,
              requested.isEmpty
                  ? UsernamePolicy.normalize(previous)
                  : requested,
            );
      final token = await SessionTokens.claims(user);
      if (_auth.currentUser?.uid != uid ||
          _auth.currentUser?.isAnonymous != false)
        return;
      final display = user.displayName?.trim() ?? '';
      await _users.completeMember(
        uid: uid,
        email: token.claims?['email'] as String? ?? user.email ?? '',
        provider: token.signInProvider ?? 'password',
        displayName:
            name ??
            (DisplayNamePolicy.validate(display).ok
                ? display
                : UsernamePolicy.fallbackFrom(user.email ?? '', uid)),
        username: handle,
      );
      if (previous.isNotEmpty &&
          handle.isNotEmpty &&
          UsernamePolicy.normalize(previous) != handle) {
        await _users.releaseUsername(previous, uid);
      }
    } on FirebaseException catch (error) {
      // Credentials are already committed. A profile outage is not a failed
      // login, and retrying registration would now report a duplicate email.
      Logs.app.log('[AUTH] member sync unavailable: ${error.code}');
    } on RegistrationFailure catch (error) {
      Logs.app.log('[AUTH] pending registration: ${error.code}');
    }
  }

  @override
  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    try {
      await PushNotificationService.instance.unregisterCurrentUser();
    } on FirebaseException catch (error) {
      Logs.app.log('[AUTH] device unregister failed: ${error.code}');
    }
    if (_auth.currentUser?.uid != uid) {
      throw FirebaseAuthException(code: 'no-current-user');
    }
    await NChatSessionClient.instance.leave(uid);
    if (_auth.currentUser?.uid != uid)
      throw FirebaseAuthException(code: 'no-current-user');
    await NChatSessionClient.instance.signOut(uid);
  }
}
