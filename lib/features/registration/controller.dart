import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/database/nova_store.dart';

import 'checkpoint.dart';
import 'verification.dart';

enum AccountStep { email, code, password, identity, linked, ready }

/// A linked account is never sent back through register, even if confirming
/// its email or saving the profile failed after the Firebase transaction.
class RegistrationController extends ChangeNotifier {
  RegistrationController({
    required this.auth,
    required this.onExisting,
    required this.onComplete,
    this.verification = const RegistrationVerification(),
    this.checkpoints = const RegistrationCheckpoints(),
    String? linkedUid,
  }) : _owner = linkedUid ?? auth.user?.uid,
       step = linkedUid == null ? AccountStep.email : AccountStep.linked,
       linked = linkedUid != null;

  final AuthProvider auth;
  final RegistrationVerification verification;
  final RegistrationCheckpoints checkpoints;
  final ValueChanged<String> onExisting;
  final VoidCallback onComplete;
  String? _owner;
  String? get uid => _owner;
  AccountStep step;
  bool linked;
  bool busy = false;
  bool _disposed = false;
  String email = '';
  String? error;
  String? rejectedHandle;
  bool _verified = false;
  int resendAt = 0;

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

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_disposed || busy || step == AccountStep.ready) return;
    busy = true;
    error = null;
    _publish();
    try {
      await action();
    } on RegistrationFailure catch (failure) {
      if (_disposed) return;
      error = failure.code;
      if (failure.retryAfter > 0) {
        _deadline(failure.retryAfter);
        if (step == AccountStep.code && _current) await _remember();
      }
      if (error == 'account-changed' || !_current) return;
      if (error == 'email-already-in-use' && !linked) {
        await checkpoints.clearChallenge(_owner!);
        if (_current && auth.isAnonymous) onExisting(email);
      } else if (error == 'expired' || error == 'verification-required') {
        step = AccountStep.code;
      }
    } on FirebaseException catch (failure) {
      error = failure.code == 'resource-exhausted'
          ? 'too-many-requests'
          : 'network';
    } finally {
      busy = false;
      _publish();
    }
  }

  Future<void> resume() => _run(() async {
    if (auth.isRestoring) await auth.initialize();
    _owner ??= auth.user?.uid;
    if (_owner == null) return;
    if (linked) {
      email = auth.user?.email?.trim().toLowerCase() ?? '';
      _check(member: true);
      if (email.isEmpty) throw const RegistrationFailure('account-changed');
      final pending = await checkpoints.challenge(_owner!);
      if (pending?.email == email) resendAt = pending!.resendAt;
      await _confirm();
      return;
    }
    _check(member: false);
    final challenge = await checkpoints.challenge(_owner!);
    if (challenge == null) return;
    _check(member: false);
    email = challenge.email;
    resendAt = challenge.resendAt;
    step = AccountStep.code;
    if (await verification.proven(email)) {
      _check(member: false);
      _verified = true;
      step = AccountStep.password;
    }
  });

  Future<void> refreshVerification() async {
    if (busy || !_current || step != AccountStep.code) return;
    final target = email;
    if (!await verification.proven(target) || busy || !_current ||
        target != email || step != AccountStep.code) return;
    await _run(() async {
      _check(member: linked);
      if (linked) {
        await _confirm();
      } else {
        _verified = true;
        step = AccountStep.password;
      }
    });
  }

  Future<void> _remember() =>
      checkpoints.saveChallenge(_owner!, (email: email, resendAt: resendAt));

  void _deadline(int seconds) {
    resendAt = DateTime.now().millisecondsSinceEpoch + seconds * 1000;
  }

  Future<void> send(String address) => _run(() async {
    if (step != AccountStep.email && step != AccountStep.code) return;
    final next = address.trim().toLowerCase();
    if (!validEmail(next)) throw const RegistrationFailure('invalid-email');
    if (_owner == null && !linked) {
      await auth.retryGuest();
      _owner = auth.user?.uid;
      if (_owner == null) throw const RegistrationFailure('network');
    }
    if (linked && next != email)
      throw const RegistrationFailure('account-changed');
    _check(member: linked);
    if (_verified &&
        email == next &&
        !linked &&
        await verification.proven(email)) {
      _check(member: false);
      step = AccountStep.password;
      return;
    }
    _verified = false;
    if (resendAt > DateTime.now().millisecondsSinceEpoch && email == next) {
      if (step == AccountStep.email) {
        final challenge = await checkpoints.challenge(_owner!);
        _check(member: linked);
        if (challenge?.email != email)
          throw const RegistrationFailure('too-many-requests');
      }
      step = AccountStep.code;
      return;
    }
    if (email != next) resendAt = 0;
    email = next;
    final cooldown = await verification.send(email);
    _check(member: linked);
    _deadline(cooldown);
    step = AccountStep.code;
    await _remember();
  });

  Future<void> verify(String code) => _run(() async {
    if (step != AccountStep.code) return;
    _check(member: linked);
    await verification.verify(email, code);
    _check(member: linked);
    if (linked) {
      await _confirm();
    } else {
      _verified = true;
      step = AccountStep.password;
    }
  });

  Future<void> _confirm() async {
    _check(member: true);
    step = AccountStep.linked;
    _publish();
    await verification.confirm(email);
    _check(member: true);
    await checkpoints.finishLink(_owner!);
    _check(member: true);
    step = AccountStep.ready;
    onComplete();
  }

  Future<void> retryConfirm() => _run(() async {
    if (linked && step == AccountStep.linked) await _confirm();
  });

  void setPassword() {
    if (busy || step != AccountStep.password) return;
    step = AccountStep.identity;
    error = null;
    _publish();
  }

  Future<void> register({
    required String password,
    required String name,
    required String username,
  }) => _run(() async {
    if (step != AccountStep.identity || linked) return;
    _check(member: false);
    final handle = UsernamePolicy.normalize(username);
    if (!UsernamePolicy.validateFormat(handle).ok)
      throw const RegistrationFailure('invalid-username');
    if (!DisplayNamePolicy.validate(name).ok)
      throw const RegistrationFailure('invalid-display-name');
    if (!await verification.proven(email)) {
      _verified = false;
      throw const RegistrationFailure('expired');
    }
    _check(member: false);
    await checkpoints.prepareLink(_owner!, handle);
    _check(member: false);
    // No credentials are retained by this controller or written to the draft.
    final ok = await auth.registerWithEmailPassword(
      email,
      password,
      DisplayNamePolicy.sanitize(name),
      username: handle,
    );
    if (_disposed) return;
    if (!ok && auth.isAnonymous) {
      final code = auth.errorCode;
      if (code == 'username-already-in-use') rejectedHandle = handle;
      if (code == 'weak-password') step = AccountStep.password;
      throw RegistrationFailure(
        code == 'credential-already-in-use'
            ? 'email-already-in-use'
            : code ?? 'unavailable',
      );
    }
    _check(member: true);
    linked = true;
    await _confirm();
  });

  void back() {
    if (busy || linked) return;
    step = switch (step) {
      AccountStep.identity => AccountStep.password,
      AccountStep.password || AccountStep.code => AccountStep.email,
      _ => step,
    };
    error = null;
    rejectedHandle = null;
    _publish();
  }
}
