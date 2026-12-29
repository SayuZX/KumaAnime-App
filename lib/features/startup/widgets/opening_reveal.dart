import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controllers/opening_controller.dart';
import 'nova_ribbon.dart';

/// The custom painter listens to the frame clock without rebuilding Home,
/// layout, semantics or window chrome for every frame.
class OpeningReveal extends StatefulWidget {
  const OpeningReveal({
    super.key,
    required this.motion,
    required this.native,
    required this.background,
  });

  final OpeningController motion;
  final Color native;
  final Color background;

  Color get surface {
    if (native == background || motion.settle == 1) return background;
    if (motion.settle == 0) return native;
    return Color.lerp(native, background, motion.surface)!;
  }

  @override
  State<OpeningReveal> createState() => _OpeningRevealState();
}

class _OpeningRevealState extends State<OpeningReveal> {
  final _ribbon = NovaRibbon();
  late bool _dark;

  @override
  void initState() {
    super.initState();
    _dark = widget.surface.g < .5;
    widget.motion.addListener(_updateBars);
  }

  @override
  void didUpdateWidget(OpeningReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motion != widget.motion) {
      oldWidget.motion.removeListener(_updateBars);
      widget.motion.addListener(_updateBars);
    }
    _dark = widget.surface.g < .5;
  }

  void _updateBars() {
    if (_dark == (widget.background.g < .5)) return;
    final dark = widget.surface.g < .5;
    if (_dark != dark) setState(() => _dark = dark);
  }

  @override
  void dispose() {
    widget.motion.removeListener(_updateBars);
    _ribbon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: (_dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
        .copyWith(
          statusBarColor: const Color(0),
          systemNavigationBarColor: const Color(0),
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness: _dark
              ? Brightness.light
              : Brightness.dark,
        ),
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _OpeningPainter(widget, _ribbon),
        willChange: true,
      ),
    ),
  );
}

class _OpeningPainter extends CustomPainter {
  _OpeningPainter(this.reveal, this.ribbon) : super(repaint: reveal.motion);

  final OpeningReveal reveal;
  final NovaRibbon ribbon;

  @override
  void paint(Canvas canvas, Size size) => ribbon.paint(
    canvas,
    size,
    reveal.surface,
    reveal.motion.settle,
    reveal.motion.dive,
  );

  @override
  bool shouldRepaint(_OpeningPainter oldDelegate) =>
      oldDelegate.reveal != reveal;
}
