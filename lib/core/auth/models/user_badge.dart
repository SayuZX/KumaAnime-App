/// Legacy profile metadata. This is not an inventory or a list of permissions.
enum UserBadge {
  founding('FOUNDING', 'Founding Member'),
  betaTester('BETA_TESTER', 'Beta Tester'),
  contributor('CONTRIBUTOR', 'Contributor'),
  developer('DEVELOPER', 'Developer'),
  translator('TRANSLATOR', 'Translator'),
  moderator('MODERATOR', 'Moderator'),
  earlySupporter('EARLY_SUPPORTER', 'Early Supporter'),
  vip('VIP', 'VIP'),
  donator('DONATOR', 'Donator');

  final String storageKey;
  final String displayLabel;

  const UserBadge(this.storageKey, this.displayLabel);

  static UserBadge? fromString(String key) {
    try {
      return UserBadge.values.firstWhere((b) => b.storageKey == key);
    } catch (_) {
      return null;
    }
  }

  static List<UserBadge> fromList(List<dynamic>? keys) {
    if (keys == null) return [];
    return keys
        .map((k) => fromString(k.toString()))
        .whereType<UserBadge>()
        .toList();
  }
}
