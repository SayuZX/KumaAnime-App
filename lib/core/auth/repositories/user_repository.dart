import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userSchema.dart';

import '../models/app_user.dart';
import '../services/username_policy.dart';

enum UsernameClaim { acquired, owned, taken }

class UserRepository {
  final NovaStore _db = NovaStore.instance;

  NovaDocument _doc(String uid) =>
      _db.collection('users').doc(uid);

  NovaDocument _index(String handle) =>
      _db.collection(UsernameIndex.collection).doc(handle);

  AppUser? _profile(NovaSnapshot doc) {
    final data = doc.data();
    if (data == null) return null;
    if (UserRead.str(data, UserFields.uid, doc.id) != doc.id) {
      throw FirebaseException(plugin: 'nova_store', code: 'data-loss');
    }
    return AppUser.fromMap(doc.id, data);
  }

  Future<AppUser?> getUser(String uid) async {
    final doc = await _doc(uid).get(serverOnly: true);
    return _profile(doc);
  }

  Stream<AppUser?> watchUser(String uid) => _doc(uid)
      .snapshots(serverOnly: true)
      .map(_profile);

  // Rules require a guest create followed by a separate member update. Never
  // replace a document created by another client between the read and write.
  Future<void> ensureGuest(String uid) => _db.runTransaction((tx) async {
    final ref = _doc(uid);
    if (!(await tx.get(ref)).exists) {
      tx.set(ref, UserSchema.guestDocument(uid: uid)..[UserFields.uid] = uid);
    }
  });

  Future<void> touchActive(String uid) async {
    try {
      await _doc(uid).update(UserSchema.touchActive());
    } on FirebaseException {
      // Presence is optional and must never create a partial user document.
    }
  }

  Future<bool> isUsernameTaken(String username, {String? exceptUid}) async {
    final handle = UsernamePolicy.normalize(username);
    if (handle.isEmpty) return false;
    final reserved = await _index(handle).get();
    if (reserved.exists) return reserved.data()?[UserFields.uid] != exceptUid;
    final legacy = await _db.collection('users')
        .where(UserFields.username, isEqualTo: handle).limit(2).get();
    return legacy.docs.any((doc) => doc.id != exceptUid);
  }

  Future<UsernameClaim> claimUsername(String username, String uid) async {
    final handle = UsernamePolicy.normalize(username);
    if (!UsernamePolicy.validateFormat(handle).ok ||
        await isUsernameTaken(handle, exceptUid: uid)) {
      return UsernameClaim.taken;
    }
    final ref = _index(handle);
    return _db.runTransaction((tx) async {
      final current = await tx.get(ref);
      if (current.exists) {
        return current.data()?[UserFields.uid] == uid
            ? UsernameClaim.owned
            : UsernameClaim.taken;
      }
      tx.set(ref, {
        ...UsernameIndex.reservation(uid, handle),
        UserFields.createdAt: NovaField.serverTimestamp(),
      });
      return UsernameClaim.acquired;
    });
  }

  Future<bool> reserveUsername(String username, String uid) async {
    try {
      return await claimUsername(username, uid) != UsernameClaim.taken;
    } on FirebaseException {
      return false;
    }
  }

  Future<void> releaseUsername(String username, String uid) async {
    final handle = UsernamePolicy.normalize(username);
    if (handle.isEmpty) return;
    try {
      await _db.runTransaction((tx) async {
        final ref = _index(handle);
        final reservation = await tx.get(ref);
        if (reservation.data()?[UserFields.uid] != uid) return;
        final profile = await tx.get(_doc(uid));
        final active = UserRead.str(profile.data() ?? const {}, UserFields.username);
        if (UsernamePolicy.normalize(active) != handle) tx.delete(ref);
      });
    } on FirebaseException {
      // An orphan reservation is never accepted for login (see below).
    }
  }

  Future<String?> emailForUsername(String username) async {
    final handle = UsernamePolicy.normalize(username);
    if (handle.isEmpty || handle.contains('/') || handle == '.' || handle == '..') {
      return null;
    }
    return _db.lookupEmail(handle);
  }

  Future<void> completeMember({
    required String uid,
    required String email,
    required String provider,
    required String displayName,
    required String username,
  }) => _db.runTransaction((tx) async {
    final ref = _doc(uid);
    final data = (await tx.get(ref)).data();
    if (data == null) throw FirebaseException(plugin: 'nova_store', code: 'not-found');
    final previous = UserRead.str(data, UserFields.username);
    final upgrade = data[UserFields.anonymous] != false;
    final patch = UserSchema.backfill(data);
    if (upgrade) {
      // Only the one-time, rules-approved guest -> member transition. Never
      // reset permissions, status, balances, subscriptions or existing badges.
      if (UserRead.strList(data, [UserFields.badges]).isNotEmpty ||
          !const ['', 'guest', 'member'].contains(UserRead.str(data, UserFields.role)) ||
          !const ['', 'Guest', 'Member'].contains(UserRead.str(data, UserFields.edition))) {
        return;
      }
      patch.addAll({
        UserFields.anonymous: false,
        UserFields.email: email,
        UserFields.provider: provider,
        UserFields.role: UserDefaults.roleMember,
        UserFields.edition: UserDefaults.editionMember,
        UserFields.badges: const [UserDefaults.badgeMember],
        UserFields.displayName: displayName,
        UserFields.nickname: displayName,
      });
    }
    if (username.isNotEmpty && (upgrade || previous.isEmpty)) {
      final reserved = await tx.get(_index(username));
      if (reserved.data()?[UserFields.uid] != uid) {
        throw FirebaseException(plugin: 'nova_store', code: 'already-exists');
      }
      patch[UserFields.username] = username;
      if (previous.isNotEmpty && previous.toLowerCase() != username) {
        patch[UserFields.usernameChangedAt] = NovaField.serverTimestamp();
      }
    }
    if (patch.isNotEmpty) {
      patch[UserFields.updatedAt] = NovaField.serverTimestamp();
      tx.update(ref, patch);
    }
  });
}
