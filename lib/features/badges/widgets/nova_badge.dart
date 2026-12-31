import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../animations/badge_reveal.dart';
import '../controllers/badge_controller.dart';
import '../data/badge_registry.dart';
import '../domain/badge_models.dart';
import '../presentation/badge_labels.dart';

/// Inline art is static by default, including in scrolling lists and grids.
class NovaBadge extends StatelessWidget {
  const NovaBadge({
    super.key,
    required this.id,
    this.size = 20,
    this.motion = BadgeMotion.still,
    this.verified = false,
  }) : assert(size > 0);

  final String id;
  final double size;
  final BadgeMotion motion;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final registry = BadgeRegistry.instance;
    if (!registry.ready) {
      return FutureBuilder<void>(
        future: registry.load(),
        builder: (context, snapshot) => registry.ready
            ? _resolved(context, registry)
            : SizedBox.square(dimension: size),
      );
    }
    return _resolved(context, registry);
  }

  Widget _resolved(BuildContext context, BadgeRegistry registry) {
    final entry = registry.byId(id);
    if (entry != null && !entry.asset.startsWith('https://')) {
      return _art(context, entry);
    }
    return ListenableBuilder(
      listenable: registry,
      builder: (context, _) => _art(context, registry.byId(id)),
    );
  }

  Widget _art(BuildContext context, BadgeEntry? entry) {
    if (entry == null) return const SizedBox.shrink();
    final labels = BadgeLabels.of(context);
    final name = entry.name(labels.locale);
    final remote = entry.asset.startsWith('https://');
    // ExactAssetImage shares the original mobile decode with banner and preview.
    final ImageProvider provider = remote
        ? CachedNetworkImageProvider(entry.asset, maxWidth: 96, maxHeight: 96)
        : ExactAssetImage(entry.asset);
    final art = Image(
      image: provider,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: verified ? name : labels.badgeName(name),
      errorBuilder: remote
          ? (_, _, _) => Semantics(
              label: labels.badgeName(name),
              child: SizedBox.square(dimension: size),
            )
          : null,
    );
    // Badge motion is provided by BadgeReveal, not a second WebP timeline.
    final image = remote ? TickerMode(enabled: false, child: art) : art;
    if (motion == BadgeMotion.still) return image;
    return BadgeReveal(
      key: ValueKey(entry.id),
      id: entry.id,
      rarity: BadgeController.instance.entry(entry.id)?.rarity ?? entry.rarity,
      motion: motion,
      child: image,
    );
  }
}
