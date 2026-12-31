import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/social/userFields.dart';

import '../models/app_user.dart';
import '../models/user_badge.dart';
import '../models/user_role.dart';
import '../repositories/auth_repository.dart';
import '../services/google_identity.dart';
import '../services/roleGate.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider(this._repository);

  final AuthRepository _repository;
  StreamSubscription<AppUser?>? _sessions;
  StreamSubscription<AppUser?>? _profiles;
  final _firstSession = Completer<void>();
  Future<void>? _initialization;
  Future<void>? _guestSignIn;
  AppUser? _identity;
  AppUser? _user;
  int _generation = 0;
  int _revision = 0;
  bool _disposed = false;
  bool _initialized = false;
  bool _busy = false;
  String? _errorCode;

  AppUser? get user => _user;
  bool get isAnonymous => _identity?.anonymous ?? true;
  bool get isRestoring => !_initialized;
  bool get isInitialized => _initialized;
  bool get isLoggedIn => !isAnonymous;
  bool get isContributor => role.hasAtLeast(UserRole.contributor);
  UserRole get role => _user?.role ?? UserRole.guest;
  List<UserBadge> get badges => _user?.badges ?? const [];
  String get rawRole => _user?.rawRole ?? UserDefaults.roleGuest;
  List<String> get permissions => _user?.permissions ?? const [];
  String get edition => _user?.edition ?? UserDefaults.editionGuest;
  bool get isVerified => _user?.isVerified ?? false;
  bool get isBusy => _busy;
  String? get errorCode => _errorCode;

  static bool _sameSession(AppUser? a, AppUser? b) =>
      a?.uid == b?.uid && a?.anonymous == b?.anonymous;

  Future<void> initialize() => _initialization ??= _restore();

  Future<void> _restore() async {
    if (_disposed) return;
    _sessions = _repository.sessions.listen(
      (session) {
        if (!_sameSession(session, _repository.session)) return;
        _syncSession(session);
        if (!_firstSession.isCompleted) _firstSession.complete();
        if (session == null && _initialized && !_busy) {
          unawaited(_ensureGuest());
        }
      },
      onError: (Object error) {
        _syncSession(_repository.session);
        if (!_firstSession.isCompleted) _firstSession.complete();
      },
    );
    // Wait for Firebase's persisted credentials before creating a new uid.
    try {
      await _firstSession.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      _syncSession(_repository.session);
    }
    if (_disposed) return;
    if (_repository.session == null) {
      try {
        await _ensureGuest().timeout(const Duration(seconds: 4));
      } on TimeoutException {
        // The original sign-in remains single-flight. The session stream will
        // deliver its result; until then only local guest features are available.
        debugPrint('[AUTH] Guest sign-in pending; continuing offline');
      }
    }
    if (_disposed) return;
    _syncSession(_repository.session);
    _initialized = true;
    notifyListeners();
  }

  Future<void> retryGuest() async {
    if (_disposed || _busy) return;
    if (!_initialized) await initialize();
    if (!_disposed && !_busy && _repository.session == null) {
      await _ensureGuest();
    }
  }

  Future<void> _ensureGuest() =>
      _guestSignIn ??= _startGuest().whenComplete(() => _guestSignIn = null);

  Future<void> _startGuest() async {
    if (_disposed || _repository.session != null) return;
    try {
      await _repository.signInAnonymously();
    } on Exception {
      // No Firebase connectivity: stay a local guest without inventing a uid.
    }
    if (!_disposed) _syncSession(_repository.session);
  }

  void _syncSession(AppUser? identity) {
    if (_disposed) return;
    if (_sameSession(identity, _identity)) {
      if (identity != null && !identical(identity, _identity)) {
        final fallback = identical(_user, _identity);
        _identity = identity;
        if (fallback) {
          _user = identity;
          notifyListeners();
        }
      }
      return;
    }
    final generation = ++_generation;
    unawaited(_profiles?.cancel());
    _profiles = null;
    RoleGate.instance.invalidate();
    _identity = identity;
    _user = identity;
    if (!_busy) _errorCode = null;
    if (identity != null) {
      _profiles = _repository.watchProfile(identity.uid).listen(
        (profile) => _applyProfile(generation, profile),
        onError: (Object error) => _applyProfile(generation, null),
      );
    }
    notifyListeners();
  }

  void _applyProfile(int generation, AppUser? profile) {
    final identity = _identity;
    if (_disposed || generation != _generation || identity == null ||
        !_sameSession(identity, _repository.session)) return;
    _revision++;
    // A guest upgrade keeps its uid. The pre-link document is not a member.
    if (profile != null && !_sameSession(identity, profile)) return;
    final next = profile == null || (identity.anonymous &&
        (profile.role != UserRole.guest || profile.permissions.isNotEmpty ||
            profile.isVerified || profile.rawBadges.isNotEmpty))
        ? identity
        : profile;
    if (identical(_user, next)) return;
    if (rawRole != next.rawRole || !listEquals(permissions, next.permissions)) {
      RoleGate.instance.invalidate();
    }
    _user = next;
    notifyListeners();
  }

  Future<void> reloadProfile() async {
    final identity = _identity;
    if (_disposed || identity == null) return;
    final generation = _generation;
    final revision = ++_revision;
    try {
      final profile = await _repository.loadProfile(identity.uid);
      if (revision == _revision) _applyProfile(generation, profile);
    } on Exception {
      // A failed one-shot read must not replace the live snapshot.
    }
  }

  Future<bool> registerWithEmailPassword(
    String email,
    String password,
    String nickname, {
    String? username,
  }) => _run(() => _repository.registerWithEmailPassword(
        email, password, nickname, username: username,
      ));

  Future<bool> signInWithEmailPassword(String identifier, String password) =>
      _run(() => _repository.signInWithEmailPassword(identifier, password));

  Future<GoogleOutcome?> signInWithGoogle({bool switching = false}) async {
    GoogleOutcome? result;
    final ok = await _run(() async {
      result = await _repository.signInWithGoogle(switching: switching);
    });
    return ok ? result : null;
  }

  Future<bool> sendPasswordReset(String identifier) =>
      _run(() => _repository.sendPasswordReset(identifier));

  Future<void> logout() async {
    final ok = await _run(() async {
      await _repository.signOut();
      if (_disposed) return;
      _syncSession(_repository.session);
      await _ensureGuest();
    });
    if (!ok && !_disposed) {
      throw FirebaseAuthException(code: _errorCode ?? 'operation-not-allowed');
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    if (_disposed || _busy) return false;
    _busy = true;
    _errorCode = null;
    notifyListeners();
    try {
      if (!_initialized) await initialize();
      if (_guestSignIn != null) await _guestSignIn;
      if (_disposed) return false;
      await action();
      return !_disposed;
    } on FirebaseAuthException catch (error) {
      _errorCode = error.code;
    } on TimeoutException {
      _errorCode = 'network-request-failed';
    } on Exception {
      _errorCode = 'unknown';
    } finally {
      if (!_disposed) _syncSession(_repository.session);
      _busy = false;
      if (!_disposed) notifyListeners();
    }
    return false;
  }

  void clearError() {
    if (_disposed || _errorCode == null) return;
    _errorCode = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (!_firstSession.isCompleted) _firstSession.complete();
    unawaited(_sessions?.cancel());
    unawaited(_profiles?.cancel());
    RoleGate.instance.invalidate();
    super.dispose();
  }
}
