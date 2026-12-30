import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/password_policy.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/database/nova_store.dart';

import 'checkpoint.dart';
import 'registration_session.dart';
import 'verification.dart';

enum RegistrationState {
  initial,
  credentialsSubmitted,
  awaitingVerification,
  verificationInProgress,
  emailVerified,
  profileSetup,
  accountInitialization,
  authenticated,
  completed,
}

enum AccountStep { email, password, code, identity, linked, ready }

class NovaRegistrationController extends ChangeNotifier {
  NovaRegistrationController({
    required this.auth,
    required this.onExisting,
    required this.onComplete,
    this.verification = const RegistrationVerification(),
    this.checkpoints = const RegistrationCheckpoints(),
    this.fromChat = false,
    String? linkedUid,
  }) : _owner = linkedUid ?? auth.user?.uid,
       linked = linkedUid != null,
       _state = linkedUid == null
           ? RegistrationState.initial
           : RegistrationState.accountInitialization;

  final AuthProvider auth;
  final RegistrationVerification verification;
  final RegistrationCheckpoints checkpoints;
  final ValueChanged<String> onExisting;
  final VoidCallback onComplete;
  final bool fromChat;
  String? _owner, _key, _envelope;
  String? get uid => _owner;
  String? get _session => _key == null ? null : RegistrationSession.id(_key!);
  RegistrationState _state;
  RegistrationState get state => _state;
  bool linked;
  bool busy = false;
  bool _disposed = false;
  String email = '';
  String? error;
  String? rejectedHandle;
  int resendAt = 0;

  AccountStep get step => switch (_state) {
    RegistrationState.initial =>
      email.isEmpty ? AccountStep.email : AccountStep.password,
    RegistrationState.credentialsSubmitted => AccountStep.password,
    RegistrationState.awaitingVerification ||
    RegistrationState.verificationInProgress => AccountStep.code,
    RegistrationState.emailVerified ||
    RegistrationState.profileSetup => AccountStep.identity,
    RegistrationState.accountInitialization =>
      linked ? AccountStep.linked : AccountStep.identity,
    RegistrationState.authenticated ||
    RegistrationState.completed => AccountStep.ready,
  };

  static final _emailPattern = RegExp(
    r"^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$",
    caseSensitive: false,
  );
  static bool validEmail(String value) {
    final email = value.trim();
    return email.length <= 254 &&
        !email.startsWith('.') &&
        !email.contains('..') &&
        !email.contains('.@') &&
        _emailPattern.hasMatch(email);
  }

  bool get _current => !_disposed && _owner != null && auth.user?.uid == _owner;
  void _check({required bool member}) {
    if (!_current ||
        auth.isLoggedIn != member ||
        (member && auth.user?.email?.trim().toLowerCase() != email)) {
      throw const RegistrationFailure('account-changed');
    }
  }

  void _move(RegistrationState next) {
    _state = next;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _key = _envelope = null;
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_disposed || busy || _state == RegistrationState.completed) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } on RegistrationFailure catch (failure) {
      if (_disposed) return;
      error = failure.code;
      if (failure.retryAfter > 0) _deadline(failure.retryAfter);
      if (!_current || error == 'account-changed') return;
      if (error == 'email-already-in-use' && !linked) {
        await checkpoints.clearChallenge(_owner!);
        if (_current && auth.isAnonymous) onExisting(email);
      } else if (error == 'registration-expired') {
        await changeAddress();
        error = failure.code;
      } else if (error == 'expired' || error == 'verification-required') {
        _move(RegistrationState.awaitingVerification);
      }
    } on FirebaseException catch (failure) {
      error = failure.code == 'resource-exhausted'
          ? 'too-many-requests'
          : 'network';
    } on TimeoutException {
      error = 'network';
    } finally {
      if (_state == RegistrationState.verificationInProgress) {
        _state = RegistrationState.awaitingVerification;
      } else if (_state == RegistrationState.accountInitialization && !linked) {
        _state = RegistrationState.profileSetup;
      } else if (_state == RegistrationState.credentialsSubmitted) {
        _state = RegistrationState.initial;
      }
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> resume() => _run(() async {
    if (auth.isRestoring) await auth.initialize();
    _owner ??= auth.user?.uid;
    if (!_current) return;
    final challenge = await checkpoints.challenge(_owner!);
    if (!_current) return;
    if (linked || auth.isLoggedIn) {
      linked = true;
      email = auth.user?.email?.trim().toLowerCase() ?? '';
      _check(member: true);
      if (email.isEmpty) throw const RegistrationFailure('account-changed');
      if (challenge?.email == email) resendAt = challenge!.resendAt;
      await _confirm();
      return;
    }
    if (challenge == null || challenge.key == null) return;
    _key = challenge.key;
    email = challenge.email;
    resendAt = challenge.resendAt;
    _move(RegistrationState.awaitingVerification);
    await _restore();
  });

  Future<void> _restore() async {
    final result = await verification.resume(email, _session!);
    _check(member: false);
    switch (result.state) {
      case 'missing':
        throw const RegistrationFailure('registration-expired');
      case 'expired':
        throw const RegistrationFailure('expired');
      case 'verified':
        _verified(result.envelope!);
      case 'awaiting':
        if (result.retryAfter > 0) _deadline(result.retryAfter);
    }
  }

  void _verified(String envelope) {
    _envelope = envelope;
    _move(RegistrationState.emailVerified);
    _move(RegistrationState.profileSetup);
  }

  Future<void> refreshVerification() async {
    if (busy || !_current || step != AccountStep.code) return;
    final target = email;
    final session = _session;
    if (linked) {
      if (!await verification.proven(target)) return;
    } else {
      final result = await verification.resume(target, session!);
      if (result.state != 'verified') return;
      if (busy ||
          !_current ||
          target != email ||
          session != _session ||
          step != AccountStep.code)
        return;
      _envelope = result.envelope;
    }
    if (busy || !_current || target != email || step != AccountStep.code)
      return;
    await _run(() async {
      _check(member: linked);
      if (linked) {
        await _confirm();
      } else {
        _verified(_envelope!);
      }
    });
  }

  Future<void> _remember() => checkpoints.saveChallenge(_owner!, (
    email: email,
    resendAt: resendAt,
    key: _key,
    fromChat: fromChat,
  ));

  void _deadline(int seconds) {
    resendAt = DateTime.now().millisecondsSinceEpoch + seconds * 1000;
  }

  Future<void> enterEmail(String address) => _run(() async {
    if (step != AccountStep.email || linked) return;
    final next = address.trim().toLowerCase();
    if (!validEmail(next)) throw const RegistrationFailure('invalid-email');
    if (_owner == null) {
      await auth.retryGuest();
      _owner = auth.user?.uid;
      if (_owner == null) throw const RegistrationFailure('network');
    }
    _check(member: false);
    email = next;
  });

  Future<void> submitCredentials(String password) => _run(() async {
    if (step != AccountStep.password || linked) return;
    _check(member: false);
    if (password.length < PasswordPolicy.minLength ||
        utf8.encode(password).length > 2048) {
      throw const RegistrationFailure('weak-password');
    }
    _move(RegistrationState.credentialsSubmitted);
    final sealed = await RegistrationSession.seal(_owner!, email, password);
    _check(member: false);
    _key = sealed.key;
    _deadline(0);
    await _remember();
    _check(member: false);
    try {
      _deadline(
        await verification.send(
          email,
          session: _session,
          envelope: sealed.envelope,
        ),
      );
    } on RegistrationFailure catch (failure) {
      if (failure.code != 'network') {
        await checkpoints.clearChallenge(_owner!);
        rethrow;
      }
      _check(member: false);
      _move(RegistrationState.awaitingVerification);
      await _restore();
      return;
    }
    _check(member: false);
    _move(RegistrationState.awaitingVerification);
    await _remember();
  });

  Future<void> resend() => _run(() async {
    if (step != AccountStep.code ||
        resendAt > DateTime.now().millisecondsSinceEpoch)
      return;
    _check(member: linked);
    final seconds = await verification.send(email, session: _session);
    _check(member: linked);
    _deadline(seconds);
    await _remember();
  });

  Future<void> verify(String code) => _run(() async {
    if (step != AccountStep.code) return;
    _check(member: linked);
    _move(RegistrationState.verificationInProgress);
    try {
      await verification.verify(email, code, session: _session);
    } on RegistrationFailure catch (failure) {
      if (failure.code != 'expired' && failure.code != 'network') rethrow;
      if (linked) {
        if (!await verification.proven(email)) rethrow;
      } else {
        await _restore();
        if (_state != RegistrationState.profileSetup) rethrow;
        return;
      }
    }
    _check(member: linked);
    if (linked) {
      await _confirm();
    } else {
      await _restore();
    }
  });

  Future<void> _confirm() async {
    _check(member: true);
    _move(RegistrationState.accountInitialization);
    await verification.confirm(email);
    _check(member: true);
    await checkpoints.finishLink(_owner!);
    _check(member: true);
    await auth.reloadProfile().timeout(const Duration(seconds: 15));
    _check(member: true);
    _move(RegistrationState.authenticated);
    _move(RegistrationState.completed);
    if (_current) onComplete();
  }

  Future<void> retryConfirm() => _run(() async {
    if (linked && step == AccountStep.linked) await _confirm();
  });

  Future<void> register({required String name, required String username}) =>
      _run(() async {
        if (_state != RegistrationState.profileSetup || linked) return;
        _check(member: false);
        final handle = UsernamePolicy.normalize(username);
        if (!UsernamePolicy.validateFormat(handle).ok)
          throw const RegistrationFailure('invalid-username');
        if (!DisplayNamePolicy.validate(name).ok)
          throw const RegistrationFailure('invalid-display-name');
        final display = DisplayNamePolicy.sanitize(name);
        _move(RegistrationState.accountInitialization);
        if (!await verification.proven(email))
          throw const RegistrationFailure('expired');
        _check(member: false);
        await checkpoints.prepareLink(_owner!, handle, display);
        _check(member: false);
        final password = await RegistrationSession.open(
          _owner!,
          email,
          _key!,
          _envelope!,
        );
        _check(member: false);
        final ok = await auth.registerWithEmailPassword(
          email,
          password,
          display,
          username: handle,
        );
        if (_disposed) return;
        if (!_current) throw const RegistrationFailure('account-changed');
        if (!ok && auth.isAnonymous) {
          final code = auth.errorCode;
          if (code == 'username-already-in-use') rejectedHandle = handle;
          throw RegistrationFailure(
            code == 'credential-already-in-use'
                ? 'email-already-in-use'
                : code ?? 'unavailable',
          );
        }
        _check(member: true);
        linked = true;
        _key = _envelope = null;
        await _confirm();
      });

  Future<void> changeAddress() async {
    if (linked || _disposed || !_current) return;
    email = '';
    resendAt = 0;
    rejectedHandle = error = _key = _envelope = null;
    _move(RegistrationState.initial);
    await checkpoints.clearChallenge(_owner!);
  }
}
