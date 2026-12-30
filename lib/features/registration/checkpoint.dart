import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:kumaanime/core/auth/repositories/user_repository.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatPolicyService.dart';
import 'package:kumaanime/core/social/userFields.dart';

import 'verification.dart';

enum RegistrationStage {
  linking,
  profile,
  privacy,
  restore,
  permissions,
  welcome,
  complete,
}

/// Only profiles that already had both a handle and a policy acceptance before
/// the checkpoint existed are grandfathered. A new signup also has a handle.
class RegistrationStatus {
  const RegistrationStatus(
    this.stage,
    this.policyAccepted,
    this.handle, {
    this.needsMarker = false,
  });

  final RegistrationStage stage;
  final bool policyAccepted, needsMarker;
  final String handle;

  bool get done =>
      policyAccepted &&
      handle.isNotEmpty &&
      stage == RegistrationStage.complete;

  factory RegistrationStatus.fromProfile(Map<String, dynamic> profile) {
    final handle = UserRead.firstStr(profile, [
      UserFields.username,
      'nchatId',
    ]).trim();
    final version = profile['chatPolicyVersion'];
    final accepted =
        version is int && version >= ChatPolicyService.currentVersion;
    final marker = profile['nchatSetup'];
    final legacy = marker == null && accepted && handle.isNotEmpty;
    final stage = legacy
        ? RegistrationStage.complete
        : RegistrationStage.values.firstWhere(
            (stage) => stage.name == marker,
            orElse: () => RegistrationStage.profile,
          );
    return RegistrationStatus(
      stage,
      accepted,
      handle,
      needsMarker: marker == null && !legacy,
    );
  }
}

/// A key alone cannot recover a password. The corresponding envelope is
/// available from the gateway only after the mailbox check on the same UID.
typedef EmailChallenge = ({
  String email,
  int resendAt,
  String? key,
  bool fromChat,
});

class RegistrationCheckpoints {
  const RegistrationCheckpoints();

  static const _secure = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  String _key(String uid) => 'nova.registration.email.$uid';

  Future<EmailChallenge?> challenge(String uid) async {
    try {
      final value = await _secure.read(key: _key(uid));
      if (value == null) return null;
      if (jsonDecode(value) case [
        String email,
        int resendAt,
        String? key,
        bool fromChat,
      ]) {
        if (key != null && !RegExp(r'^[A-Za-z0-9_-]{43}=$').hasMatch(key)) {
          await clearChallenge(uid);
          return null;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        if (resendAt > now - const Duration(hours: 1).inMilliseconds &&
            resendAt <= now + const Duration(hours: 1).inMilliseconds) {
          return (
            email: email,
            resendAt: resendAt,
            key: key,
            fromChat: fromChat,
          );
        }
      }
      await clearChallenge(uid);
    } on FormatException {
      await clearChallenge(uid);
    } on PlatformException {
      // Device storage can be locked. Ask for the email again, never trust a
      // locally cached verification state or downgrade to plaintext storage.
    } on MissingPluginException {
      // Secure storage isn't available on every Nova platform.
    }
    return null;
  }

  Future<void> saveChallenge(String uid, EmailChallenge challenge) => _persist(
    uid,
    jsonEncode([
      challenge.email,
      challenge.resendAt,
      challenge.key,
      challenge.fromChat,
    ]),
  );
  Future<void> clearChallenge(String uid) => _persist(uid, null);

  Future<void> _persist(String uid, String? value) async {
    try {
      await _secure.write(key: _key(uid), value: value);
    } on PlatformException {
      if (value != null) throw _unavailable;
    } on MissingPluginException {
      if (value != null) throw const RegistrationFailure('unavailable');
    }
  }

  static const _changed = RegistrationFailure('account-changed');
  static const _unavailable = RegistrationFailure('network');

  NovaDocument _owner(String uid) {
    if (NovaStore.instance.currentUid != uid) throw _changed;
    return NovaStore.instance.collection('users').doc(uid);
  }

  Future<Map<String, dynamic>> read(String uid) async {
    final snapshot = await _owner(uid).get(serverOnly: true);
    return snapshot.data() ?? (throw _unavailable);
  }

  Future<void> prepareLink(
    String uid,
    String handle,
    String displayName,
  ) async {
    final owner = _owner(uid);
    // Startup may have restored a guest offline, before its Nova document was
    // created. The server requires creation and promotion in distinct commits.
    await UserRepository().ensureGuest(uid);
    await NovaStore.instance.runTransaction((tx) async {
      final profile = (await tx.get(owner)).data();
      if (profile == null) throw _unavailable;
      if (profile[UserFields.anonymous] != true) throw _changed;
      final old = profile['nchatSetupHandle'];
      if (old == handle &&
          profile['nchatSetupName'] == displayName &&
          profile['nchatSetup'] == RegistrationStage.linking.name)
        return;
      // A crash can leave a reservation without a credential. Release only this
      // UID's unused claim; the live username must never be detached here.
      if (old is String &&
          old != handle &&
          old != profile[UserFields.username] &&
          UsernamePolicy.validateFormat(old).ok) {
        final previous = NovaStore.instance
            .collection(UsernameIndex.collection)
            .doc(old);
        if ((await tx.get(previous)).data()?[UserFields.uid] == uid)
          tx.delete(previous);
      }
      tx.update(owner, {
        'nchatSetup': RegistrationStage.linking.name,
        'nchatSetupHandle': handle,
        'nchatSetupName': displayName,
      });
    });
  }

  /// Resume after a successful link whose Nova transaction was interrupted.
  /// Never run fallback name assignment for such a member: it would compete
  /// with the already reserved handle and could publish an email-derived ID.
  Future<bool> repairLinkedProfile(User user, UserRepository users) async {
    final uid = user.uid;
    final profile = await read(uid);
    if (profile['nchatSetup'] != RegistrationStage.linking.name) return false;
    if (profile[UserFields.anonymous] == false) return true;
    final handle = profile['nchatSetupHandle'];
    if (handle is! String || !UsernamePolicy.validateFormat(handle).ok)
      throw _unavailable;
    final token = await SessionTokens.claims(user, refresh: true);
    final email = token.claims?['email'];
    if (user.isAnonymous ||
        user.uid != FirebaseAuth.instance.currentUser?.uid ||
        email is! String ||
        email.isEmpty ||
        email != user.email ||
        token.signInProvider != 'password') {
      throw _changed;
    }
    final displayName =
        (profile['nchatSetupName'] as String? ?? user.displayName)?.trim() ??
        '';
    await users.completeMember(
      uid: uid,
      email: email,
      provider: 'password',
      displayName: DisplayNamePolicy.validate(displayName).ok
          ? displayName
          : handle,
      username: handle,
    );
    return true;
  }

  Future<void> finishLink(String uid) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid || user.isAnonymous) throw _changed;
    if (await repairLinkedProfile(user, UserRepository())) {
      await advance(uid, RegistrationStage.profile);
    }
    await clearChallenge(uid);
  }

  Future<void> advance(String uid, RegistrationStage stage) =>
      _owner(uid).update({'nchatSetup': stage.name});
}
