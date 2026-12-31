import 'package:material_ui/material_ui.dart';

import '../data/badge_registry.dart';
import 'nova_badge.dart';

/// [rank] is the server's zero-based XP tier, not a cosmetic grant.
class NovaRankBadge extends StatelessWidget {
  const NovaRankBadge({super.key, required this.rank, this.size = 28});

  final int rank;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (rank < 0 || rank >= BadgeRegistry.rankIds.length) {
      return const SizedBox.shrink();
    }
    return NovaBadge(id: BadgeRegistry.rankIds[rank], size: size);
  }
}
