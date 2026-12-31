import 'package:flutter/widgets.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_frame.dart';
import 'package:kumaanime/features/cosmetics/providers/cosmetic_provider.dart';
import 'original_motion.dart';

class AvatarDecorationRenderer extends StatelessWidget {
  const AvatarDecorationRenderer({
    super.key,
    required this.id,
    required this.local,
    required this.animate,
    required this.thumbnail,
    required this.playId,
    this.loadingIndicator,
  });

  final String id;
  final DecorationModel? local;
  final bool animate, thumbnail;
  final Object playId;
  final Widget? loadingIndicator;

  @override
  Widget build(BuildContext context) {
    final item = local;
    return CosmeticProvider(
      id: id,
      builder: (context, asset) {
        if (asset == null || asset.slot != DecorationSlot.avatar) {
          return item == null ? const SizedBox.shrink() : _still(item, thumbnail);
        }
        if (!asset.original && item != null && !animate) return _still(item, thumbnail);
        if (asset.original && animate) {
          return OriginalMotion(
            key: ValueKey((id, playId)),
            item: asset,
            loadingIndicator: loadingIndicator,
          );
        }
        return CosmeticArt(
          item: asset,
          animate: animate,
          playId: playId,
          thumbnail: thumbnail && !animate,
          loadingIndicator: loadingIndicator,
        );
      },
    );
  }

  Widget _still(DecorationModel item, bool small) => Image.asset(
    small ? item.thumbnailAsset : item.staticAsset,
    frameBuilder: CosmeticFrame.avatarFrame,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) =>
        small ? _still(item, false) : const SizedBox.shrink(),
  );
}
