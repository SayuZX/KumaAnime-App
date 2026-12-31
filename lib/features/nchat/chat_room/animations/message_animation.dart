import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

Duration roomMotion(BuildContext context) {
  if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
    return Duration.zero;
  }
  return NChatLook.of(context).duration;
}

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
    if (!enter && !removing) return child;
    final duration = roomMotion(context);
    if (duration == Duration.zero)
      return removing ? const SizedBox.shrink() : child;
    final intensity = NChatLook.of(context).animationIntensity / 100;
    return _Transition(
      duration: duration,
      intensity: intensity,
      mine: mine,
      removing: removing,
      child: child,
    );
  }
}

class _Transition extends StatefulWidget {
  const _Transition({
    required this.duration,
    required this.intensity,
    required this.mine,
    required this.removing,
    required this.child,
  });

  final Duration duration;
  final double intensity;
  final bool mine;
  final bool removing;
  final Widget child;

  @override
  State<_Transition> createState() => _TransitionState();
}

class _TransitionState extends State<_Transition> with TickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    _play();
  }

  @override
  void didUpdateWidget(_Transition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.removing != widget.removing) _play();
  }

  void _play() {
    final controller = _controller ??= AnimationController(vsync: this);
    controller.duration = widget.duration;
    controller.forward(from: 0).then((_) {
      if (!mounted || controller.isAnimating) return;
      controller.dispose();
      setState(() => _controller = null);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = widget.removing
        ? Curves.easeIn
        : widget.mine ? NovaMotion.spring : AppAnimations.curve;
    final animation = _controller ?? kAlwaysCompleteAnimation;
    return AnimatedBuilder(
      animation: animation,
      child: widget.child,
      builder: (context, child) {
        final t = curve.transform(animation.value);
        final progress = widget.removing ? 1.0 - t : t;
        final alpha = progress.clamp(0.0, 1.0);
        final fading = Opacity(opacity: alpha, child: child);
        if (widget.removing) {
          return ClipRect(child: Align(heightFactor: alpha, child: fading));
        }
        final offset = (1 - progress) * widget.intensity;
        return Transform.translate(
          offset: Offset(0, offset * AppSpacing.sm),
          child: widget.mine
              ? Transform.scale(
                  scale: 1 - offset * .08,
                  alignment: AlignmentDirectional.bottomEnd.resolve(Directionality.of(context)),
                  child: fading,
                )
              : fading,
        );
      },
    );
  }
}
