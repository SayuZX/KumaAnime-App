import 'package:flutter/widgets.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'original_motion.dart';

class ProfileEffectRenderer extends StatelessWidget {
  const ProfileEffectRenderer({
    super.key,
    required this.item,
    required this.intensity,
    required this.playId,
    required this.duration,
    required this.onFinished,
    this.parallax,
    this.loadingIndicator,
  });

  final CosmeticItem item;
  final double intensity;
  final Object? playId;
  final Duration duration;
  final ValueGetter<Offset>? parallax;
  final VoidCallback onFinished;
  final Widget? loadingIndicator;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: intensity,
    child: item.original ? OriginalMotion(
      key: ValueKey((item.id, playId)),
      item: item,
      limit: duration < ProfileEffectSettings.maxDuration ? duration : null,
      loadingIndicator: loadingIndicator,
      parallax: parallax,
    ) : CosmeticArt(
      item: item,
      animate: true,
      showStill: false,
      playId: playId,
      duration: duration,
      parallax: parallax,
      onFinished: onFinished,
      loadingIndicator: loadingIndicator,
    ),
  );
}
