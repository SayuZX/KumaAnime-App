import 'package:kumaanime/core/database/nova_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/social/userFields.dart';

class RoleGate {
  RoleGate._();

  static final RoleGate instance = RoleGate._();

  static const chatAllowedRoles = {
    'member',
    'beta_tester',
    'betatester',
    'contributor',
    'moderator',
    'admin',
    'administrator',
    'developer',
    'owner',
    'founder',
  };

  String? _uid;
  String _role = UserDefaults.roleGuest;
  List<String> _permissions = const [];
  DateTime? _fetchedAt;
  int _generation = 0;
  Future<String>? _pending;

  String? get _currentUid {
    if (!FirebaseBootstrap.supportsMobile) return null;
    final user = FirebaseAuth.instance.currentUser;
    return user == null || user.isAnonymous ? null : user.uid;
  }

  bool get _fresh => _fetchedAt != null &&
      DateTime.now().difference(_fetchedAt!) < const Duration(minutes: 5);

  List<String> get permissions =>
      _fresh && _uid == _currentUid ? _permissions : const [];

  bool hasPermission(String permission) =>
      permissions.contains(permission.toLowerCase().trim());

  Future<String> fetchRole({bool force = false}) async {
    final uid = _currentUid;
    if (uid != _uid || force) invalidate();
    if (uid == null) return UserDefaults.roleGuest;
    if (_fresh) return _role;
    _uid = uid;
    final generation = _generation;
    try {
      return await (_pending ??= _fetch(uid, generation));
    } finally {
      if (generation == _generation) _pending = null;
    }
  }

  Future<String> _fetch(String uid, int generation) async {
    try {
      final snap = await NovaStore.instance
          .collection('users')
          .doc(uid)
          .get(serverOnly: true);
      if (_generation != generation || _currentUid != uid) {
        return UserDefaults.roleGuest;
      }
      final data = snap.data();
      if (data == null || UserRead.flag(data, UserFields.anonymous) ||
          UserRead.str(data, UserFields.uid, uid) != uid) {
        invalidate();
        return UserDefaults.roleGuest;
      }
      final role = UserRead.str(data, UserFields.role, UserDefaults.roleGuest)
          .toLowerCase().trim();
      _permissions = List.unmodifiable(UserRead.strList(data, [UserFields.permissions])
          .map((p) => p.toLowerCase().trim()));
      _role = role.isEmpty ? UserDefaults.roleGuest : role;
      _fetchedAt = DateTime.now();
      return _role;
    } on FirebaseException catch (error) {
      Logs.app.log('[ROLE] role unavailable: ${error.code}');
      return UserDefaults.roleGuest;
    }
  }

  Future<bool> canUsePrivateChat({bool force = false}) async {
    final uid = _currentUid;
    if (uid == null) return false;
    final role = await fetchRole(force: force);
    return _currentUid == uid &&
        (chatAllowedRoles.contains(role.replaceAll(' ', '_')) ||
            chatAllowedRoles.contains(role.replaceAll(' ', '')));
  }

  void invalidate() {
    _generation++;
    _pending = null;
    _uid = null;
    _role = UserDefaults.roleGuest;
    _permissions = const [];
    _fetchedAt = null;
  }
}
