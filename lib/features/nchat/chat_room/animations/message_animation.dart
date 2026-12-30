import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

Duration roomMotion(BuildContext context) =>
    NChatTokens.reduceMotion ||
        MediaQuery.disableAnimationsOf(context) ||
        NChatLook.of(context).animationIntensity == 0
    ? Duration.zero
    : NChatLook.of(context).duration;

class NChatMessageAnimation extends StatelessWidget {
  const NChatMessageAnimation({
    super.key,
    required this.mine,
    required this.enter,
    required this.removing,
    required this.child,
  });
  final bool mine;
  final bool enter;
  final bool removing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = roomMotion(context);
    if (duration == Duration.zero)
      return removing ? const SizedBox.shrink() : child;
    final intensity = NChatLook.of(context).animationIntensity / 100;
    return TweenAnimationBuilder<double>(
      duration: duration,
      tween: Tween(begin: enter ? 0.0 : 1.0, end: removing ? 0.0 : 1.0),
      curve: removing
          ? Curves.easeIn
          : mine
          ? NovaMotion.spring
          : AppAnimations.curve,
      child: child,
      builder: (context, progress, child) {
        final alpha = progress.clamp(0.0, 1.0);
        final fading = Opacity(opacity: alpha, child: child);
        if (removing)
          return ClipRect(
            child: Align(heightFactor: alpha, child: fading),
          );
        return Transform.translate(
          offset: Offset(0, (1 - progress) * AppSpacing.sm * intensity),
          child: mine
              ? Transform.scale(
                  scale: 1 - (1 - progress) * .08 * intensity,
                  alignment: AlignmentDirectional.bottomEnd.resolve(
                    Directionality.of(context),
                  ),
                  child: fading,
                )
              : fading,
        );
      },
    );
  }
}
