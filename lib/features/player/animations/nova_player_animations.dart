import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Centralized motion tokens for Nova's cinematic player overlay.
class NovaPlayerMotion {
  const NovaPlayerMotion._();

  static bool reduced(BuildContext context) =>
      AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);

  static Duration overlayFade(BuildContext context) =>
      reduced(context) ? Duration.zero : const Duration(milliseconds: 220);

  static Duration hudFade(BuildContext context) =>
      reduced(context) ? Duration.zero : const Duration(milliseconds: 160);

  static Duration glyphSwap(BuildContext context) =>
      reduced(context) ? Duration.zero : const Duration(milliseconds: 170);

  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve easeInOut = Curves.easeInOutCubic;
}

/// Fades and subtly translates player chrome without triggering parent rebuilds
/// or intercepting touches when hidden.
class NovaAnimatedOverlay extends StatelessWidget {
  const NovaAnimatedOverlay({
    super.key,
    required this.visible,
    required this.child,
    this.slideOffset = Offset.zero,
    this.ignorePointerWhenHidden = true,
  });

  final bool visible;
  final Widget child;
  final Offset slideOffset;
  final bool ignorePointerWhenHidden;

  @override
  Widget build(BuildContext context) {
    final duration = NovaPlayerMotion.overlayFade(context);
    final effectiveOffset =
        visible || NovaPlayerMotion.reduced(context) ? Offset.zero : slideOffset;

    return IgnorePointer(
      ignoring: ignorePointerWhenHidden && !visible,
      child: AnimatedOpacity(
        duration: duration,
        curve: NovaPlayerMotion.easeOut,
        opacity: visible ? 1.0 : 0.0,
        child: AnimatedSlide(
          duration: duration,
          curve: NovaPlayerMotion.easeOut,
          offset: effectiveOffset,
          child: child,
        ),
      ),
    );
  }
}

/// Smooth scale-and-fade morph between Play and Pause icons with zero layout jitter.
class NovaPlayPauseGlyph extends StatelessWidget {
  const NovaPlayPauseGlyph({
    super.key,
    required this.isPlaying,
    this.size = 34,
    this.color = Colors.white,
  });

  final bool isPlaying;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final duration = NovaPlayerMotion.glyphSwap(context);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: NovaPlayerMotion.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.78, end: 1.0).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        );
      },
      child: Icon(
        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        key: ValueKey<bool>(isPlaying),
        size: size,
        color: color,
      ),
    );
  }
}
