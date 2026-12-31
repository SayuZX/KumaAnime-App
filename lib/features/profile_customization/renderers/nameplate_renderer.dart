import 'package:flutter/widgets.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';

class NameplateRenderer extends StatelessWidget {
  const NameplateRenderer({
    super.key,
    required this.item,
    required this.animate,
    required this.playId,
    this.claimEntrance,
    this.loadingIndicator,
  });

  final CosmeticItem item;
  final bool animate;
  final Object? playId;
  final bool Function()? claimEntrance;
  final Widget? loadingIndicator;

  @override
  Widget build(BuildContext context) => CosmeticArt(
    item: item,
    animate: animate,
    thumbnail: !animate,
    maskNameplate: true,
    playId: playId,
    claimEntrance: claimEntrance,
    loadingIndicator: loadingIndicator,
  );
}
