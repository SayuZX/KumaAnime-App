import 'package:kumaanime/features/badges/animations/badge_reveal.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:material_ui/material_ui.dart';

import '../progress_state.dart';

abstract final class ProgressArt {
  static const badge = 32.0;
  static const tile = 56.0;
  static const profile = 72.0;
  static const hero = 96.0;

  static Color rankTint(NovaRank rank) => const [
    Color(0xffd5824d), Color(0xffadc3de), Color(0xffffb638),
    Color(0xff49d8c7), Color(0xff54beff), Color(0xffad7dff),
    Color(0xffff586f), Color(0xff8181ff), Color(0xffffd569),
    Color(0xffffe9ae),
  ][rank.index];

  static String missionId(String category) => switch (category) {
    'daily' => 'nova_achievements_early_bird',
    'weekly' => 'nova_achievements_shooting_star',
    'monthly' => 'nova_achievements_on_fire',
    'community' => 'nova_nchat_strong_bond',
    'achievement' => 'nova_achievements_champion',
    _ => BadgeRegistry.canonicalId(category),
  };
}

class AchievementArt extends StatelessWidget {
  const AchievementArt({
    super.key,
    required this.item,
    required this.label,
    this.size = ProgressArt.tile,
    this.collected = false,
    this.motion = BadgeMotion.still,
  });

  final ProgressItem item;
  final String label;
  final double size;
  final bool collected;
  final BadgeMotion motion;

  @override
  Widget build(BuildContext context) {
    final rank = item.rank;
    final id = rank != null
        ? BadgeRegistry.rankIds[rank.index]
        : item.key.startsWith('mission_')
        ? ProgressArt.missionId(item.category)
        : BadgeRegistry.canonicalId(item.category);
    Widget image = NovaBadge(id: id, size: size, motion: motion);
    if (!collected && !item.completed) {
      image = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .213, .715, .072, 0, 0,
          .213, .715, .072, 0, 0,
          .213, .715, .072, 0, 0,
          0, 0, 0, .63, 0,
        ]),
        child: image,
      );
    }
    return Semantics(
      label: label,
      image: true,
      excludeSemantics: true,
      child: image,
    );
  }
}
