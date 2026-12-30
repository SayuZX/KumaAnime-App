import 'package:kumaanime/l10n/generated/app_localizations.dart';

class BadgeDef {
  const BadgeDef(this.id, this.name);
  final String id, name;

  String label(AppLocalizations loc) => switch (id) {
    'member_1m' => loc.profileMemberMonth,
    'member_1y' => loc.profileMemberYear,
    _ => name,
  };
}

/// Account tenure and subscription badges are separate from XP rewards.
class RankSystem {
  static const loyaltyBadges = [
    BadgeDef('member_1m', 'Member 1 Bulan'),
    BadgeDef('member_1y', 'Member 1 Tahun'),
  ];
  static const specialBadges = [
    BadgeDef('founding', 'Founding Member'),
    BadgeDef('early_supporter', 'Early Supporter'),
    BadgeDef('beta_tester', 'Beta Tester'),
  ];

  static BadgeDef subscriptionBadge(String id) => switch (id.toUpperCase()) {
    'SUPPORTER' => const BadgeDef('SUPPORTER', 'Supporter'),
    'PREMIUM' => const BadgeDef('PREMIUM', 'Premium'),
    'EARLY_ACCESS' => const BadgeDef('EARLY_ACCESS', 'Early Access'),
    _ => BadgeDef(id, id.replaceAll('_', ' ')),
  };

  static List<BadgeDef> earnedBadges({
    required int ageDays,
    required Set<String> granted,
  }) {
    final ids = granted.map((id) => id.trim().toLowerCase()).toSet();
    return [
      if (ageDays >= 30) loyaltyBadges[0],
      if (ageDays >= 365) loyaltyBadges[1],
      for (final badge in specialBadges)
        if (ids.contains(badge.id)) badge,
    ];
  }
}
