abstract final class SpacePermissions {
  static const ownerOnly = {
    'role',
    'assign',
    'customRole',
    'transfer',
    'delete',
  };
  static const moderator = {'moderate', 'pin', 'announce'};
  static const grants = {...moderator, 'invite', 'channels'};

  static bool allows({
    required String permission,
    required bool owner,
    required bool admin,
    required bool isModerator,
    required Object? custom,
  }) {
    if (owner) return true;
    if (ownerOnly.contains(permission)) return false;
    if (admin) return true;
    if (isModerator && moderator.contains(permission)) return true;
    return grants.contains(permission) &&
        custom is List &&
        custom.contains(permission);
  }
}
