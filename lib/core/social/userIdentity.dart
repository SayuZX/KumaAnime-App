import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/social/userFields.dart';

class UserIdentity {
  UserIdentity._();

  static const String _verifiedKey = 'verified';

  static bool isFounderRole(String? role) {
    if (role == null) return false;
    if (role.trim().isEmpty) return false;
    return UserRole.fromString(role) == UserRole.founder;
  }

  static bool isFounder(Map<dynamic, dynamic> data) {
    if (isFounderRole(UserRead.str(data, UserFields.role))) return true;
    for (final entry in UserRead.strList(data, const [UserFields.permissions])) {
      if (isFounderRole(entry)) return true;
    }
    return false;
  }

  static bool isVerified(Map<dynamic, dynamic> data) {
    if (UserRead.flag(data, _verifiedKey)) return true;
    if (_isVerifiedStatus(UserRead.str(data, UserFields.status))) return true;
    return isFounder(data);
  }

  static bool isVerifiedRole(
    String? role, {
    bool verifiedFlag = false,
    String status = '',
  }) {
    if (verifiedFlag) return true;
    if (_isVerifiedStatus(status)) return true;
    return isFounderRole(role);
  }

  static bool _isVerifiedStatus(String status) =>
      status.trim().toLowerCase() == UserDefaults.statusVerified.toLowerCase();
}
