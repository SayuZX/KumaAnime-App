import 'package:flutter/widgets.dart';

/// Only the profile participates in layout and hit testing. Scroll offsets
/// never enter the effect transform, including when the avatar moves.
class NovaProfileEffectLayer extends StatelessWidget {
  const NovaProfileEffectLayer({super.key, required this.child, this.effect});

  final Widget child;
  final Widget? effect;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      child,
      if (effect case final art?)
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(child: RepaintBoundary(child: art)),
          ),
        ),
    ],
  );
}
