import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Stagger the leading items only. A lazy item must never wait for its index.
class AppEntrance extends StatelessWidget {
  const AppEntrance({super.key, this.index = 0, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppAnimations.reduce || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final delay = index.clamp(0, 4) * .12;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppAnimations.normal * (1 + delay),
      curve: Interval(delay / (1 + delay), 1, curve: AppAnimations.enter),
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 10),
          child: child,
        ),
      ),
    );
  }
}

/// A zero-duration AnimatedSize can synchronously request another layout
/// while measuring a changed child. Skip the render object when motion is off.
class AppAnimatedSize extends StatelessWidget {
  const AppAnimatedSize({
    super.key,
    required this.duration,
    this.alignment = Alignment.center,
    this.curve = AppAnimations.curve,
    required this.child,
  });

  final Duration duration;
  final AlignmentGeometry alignment;
  final Curve curve;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero || AppAnimations.disabled(context))
      return child;
    return AnimatedSize(
      duration: duration,
      alignment: alignment,
      curve: curve,
      child: child,
    );
  }
}

/// Key the child by visible state, not by values that change every frame.
class AppSwap extends StatelessWidget {
  const AppSwap({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppAnimations.reduce || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return AnimatedSwitcher(
      duration: AppAnimations.normal,
      reverseDuration: AppAnimations.fast,
      switchInCurve: AppAnimations.curve,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween(begin: const Offset(0, .025), end: Offset.zero),
          ),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.center,
        children: [
          for (final old in previous)
            ExcludeSemantics(child: IgnorePointer(child: old)),
          if (current != null) current,
        ],
      ),
      child: child,
    );
  }
}
