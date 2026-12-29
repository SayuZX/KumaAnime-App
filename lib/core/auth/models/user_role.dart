enum UserRole {
  guest(0),
  member(1),
  contributor(2),
  moderator(3),
  developer(4),
  admin(5),
  owner(6),
  founder(7);

  final int level;
  const UserRole(this.level);

  bool hasAtLeast(UserRole requiredRole) => level >= requiredRole.level;

  static const Map<String, UserRole> _aliases = {
    'administrator': UserRole.admin,
    'beta_tester': UserRole.member,
    'betatester': UserRole.member,
    'dev': UserRole.developer,
    'mod': UserRole.moderator,
  };

  static UserRole fromString(String? roleStr) {
    if (roleStr == null) return UserRole.guest;
    final key = roleStr.toLowerCase().trim().replaceAll(' ', '_');
    if (key.isEmpty) return UserRole.guest;
    final alias = _aliases[key];
    if (alias != null) return alias;
    return UserRole.values.firstWhere(
      (e) => e.name == key,
      orElse: () => UserRole.guest,
    );
  }
}
