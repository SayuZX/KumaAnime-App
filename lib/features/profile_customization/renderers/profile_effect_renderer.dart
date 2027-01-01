import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart' show NovaProfileMetrics;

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
    child: item.original
        ? LayoutBuilder(
            builder: (context, bounds) {
              // Fit the *profile width*, not the remaining screen height. Otherwise
              // showing a toolbar draws the two edges through the user's name.
              final width = math.min(bounds.maxWidth, NovaProfileMetrics.contentWidth);
              final height = width / NovaProfileMetrics.effectAspect;
              return OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: width,
                maxWidth: width,
                minHeight: height,
                maxHeight: height,
                child: OriginalMotion(
                  key: ValueKey((item.id, playId)),
                  item: item,
                  limit: duration < ProfileEffectSettings.maxDuration ? duration : null,
                  onFinished: onFinished,
                  loadingIndicator: loadingIndicator,
                  parallax: parallax,
                ),
              );
            },
          )
        : CosmeticArt(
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
