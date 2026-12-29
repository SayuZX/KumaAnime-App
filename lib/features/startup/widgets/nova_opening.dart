import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/theme/nova_palette.dart';

import '../controllers/opening_controller.dart';
import 'opening_reveal.dart';

/// One overlay for the entire launch. Settings unlock motion; a ready first
/// page unlocks the dive. Neither gate delays the application underneath.
class NovaOpening extends StatefulWidget {
  const NovaOpening({
    super.key,
    required this.ready,
    required this.child,
    this.preferencesReady = true,
    this.reduceMotion = false,
    this.background,
    this.onRevealed,
  });

  final bool ready;
  final bool preferencesReady;
  final bool reduceMotion;
  final Color? background;
  final VoidCallback? onRevealed;
  final Widget child;

  @override
  State<NovaOpening> createState() => _NovaOpeningState();
}

class _NovaOpeningState extends State<NovaOpening>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _motion = OpeningController(this, _finish);
  bool _covered = true;
  Color? _native;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NovaOpening oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (!_covered) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _motion.sync(
      ready: widget.ready,
      preferencesReady: widget.preferencesReady,
      reduceMotion:
          widget.reduceMotion ||
          MediaQuery.disableAnimationsOf(context) ||
          lifecycle == AppLifecycleState.hidden ||
          lifecycle == AppLifecycleState.paused,
    );
    if (_motion.complete) _uncover();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A transient interruption (e.g. Control Center) isn't a background trip.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      setState(_sync);
    }
  }

  void _uncover() {
    _covered = false;
    WidgetsBinding.instance.removeObserver(this);
    if (widget.onRevealed != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRevealed?.call();
      });
    }
  }

  void _finish() => setState(_uncover);

  @override
  void dispose() {
    if (_covered) WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _covered,
          child: ExcludeSemantics(
            excluding: _covered,
            child: ScaleTransition(
              scale: _covered ? _motion.pageScale : kAlwaysCompleteAnimation,
              child: RepaintBoundary(child: widget.child),
            ),
          ),
        ),
        if (_covered) _buildOverlay(context),
      ],
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final system = MediaQuery.platformBrightnessOf(context) == Brightness.dark
        ? NovaPalette.dark.background
        : NovaPalette.light.background;
    return Semantics(
      container: true,
      label: 'Nova',
      textDirection: TextDirection.ltr,
      child: AbsorbPointer(
        child: OpeningReveal(
          motion: _motion,
          native: _native ??= system,
          background: widget.background ?? system,
        ),
      ),
    );
  }
}
