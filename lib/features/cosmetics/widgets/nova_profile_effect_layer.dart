import 'package:flutter/widgets.dart';

/// Only the profile determines the bounds. Parallax cannot bleed into nearby
/// controls, and the input and semantics trees belong to the profile alone.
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
            child: ExcludeSemantics(child: ClipRect(child: RepaintBoundary(child: art))),
          ),
        ),
    ],
  );
}
