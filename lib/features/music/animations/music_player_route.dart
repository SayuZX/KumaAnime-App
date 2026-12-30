import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

enum _Preview { drag, predictive }

/// One animation drives the sheet, the artwork Hero and the navigator. The
/// full player stays laid out at screen size, even during a partial back drag.
class MusicPlayerRoute extends PageRouteBuilder<void> {
  MusicPlayerRoute({
    required this.music,
    required this.mini,
    required this.reducedMotion,
    required super.pageBuilder,
    double openingVelocity = 0,
  }) : _velocity = openingVelocity,
       super(
         allowSnapshotting: false,
         transitionDuration: reducedMotion ? Duration.zero : AppAnimations.page,
         reverseTransitionDuration: reducedMotion
             ? Duration.zero
             : AppAnimations.pageReverse,
       );

  final MusicController music;
  final GlobalKey mini;
  final bool reducedMotion;
  late final _back = _PlayerBackObserver(this);
  Rect? _origin;
  double _velocity;
  double _drag = 0;
  _Preview? _preview;
  bool _covered = false;

  // Unlike ModalRoute.animation this never reports a completed transition on
  // the offstage frame in which Hero measures the destination artwork.
  Animation<double>? get presentationAnimation => controller?.view;

  @override
  void install() {
    super.install();
    WidgetsBinding.instance.addObserver(_back);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_back);
    if (_preview != null) {
      _preview = null;
      navigator?.didStopUserGesture();
    }
    super.dispose();
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    _covered = false;
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    final covered = nextRoute != null;
    if (covered == _covered) return;
    _covered = covered;
    if (!covered) return;
    // A failed frame has already detached, but its reconnect intent must not
    // survive navigation. Only hide the request this route was presenting.
    final request = music.videoRequest;
    scheduleMicrotask(() => music.hideVideo(request));
  }

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  void _measureMini() {
    final box = mini.currentContext?.findRenderObject() as RenderBox?;
    final overlay = navigator?.overlay?.context.findRenderObject();
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty)
      return;
    final origin = MatrixUtils.transformRect(
      box.getTransformTo(overlay),
      Offset.zero & box.size,
    );
    if (origin.isFinite && !origin.isEmpty) _origin = origin;
  }

  double get _travel => math.max(1.0, _origin?.top ?? 1.0);

  void _measureAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator != null) _measureMini();
    });
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final duration = forward ? transitionDuration : reverseTransitionDuration;
    if (duration == Duration.zero) return null;
    if (_preview == null) {
      _measureMini();
      // Measure after the final drag frame or an offstage rotation, too.
      _measureAfterLayout();
    }
    final velocity = _velocity;
    _velocity = 0;
    return SpringSimulation(
      SpringDescription.withDurationAndBounce(duration: duration),
      controller!.value,
      forward ? 1 : 0,
      (velocity / _travel).clamp(-6.0, 6.0),
      snapToEnd: true,
      tolerance: const Tolerance(distance: .001, velocity: .05),
    );
  }

  bool get _canPreview =>
      !reducedMotion &&
      music.current != null &&
      !music.videoCanAttach &&
      isCurrent &&
      !popGestureInProgress &&
      popGestureEnabled;

  void _beginPreview(_Preview source) {
    _measureMini();
    _measureAfterLayout();
    _preview = source;
    handleStartBackGesture(progress: 1);
  }

  void _updatePreview(double progress) {
    if (_preview == null) return;
    handleUpdateBackGestureProgress(progress: progress.clamp(.001, .99999));
  }

  void _finishPreview({required bool pop}) {
    if (_preview == null) return;
    final nav = navigator;
    // TransitionRoute.handleCommitBackGesture resets the controller to 1.
    // Instead, hand the exact release position to the pop or return spring.
    if (pop && isCurrent) {
      nav!.pop();
    } else if (isActive && !controller!.isCompleted) {
      final spring = createSimulation(forward: true);
      if (spring == null) {
        controller!.forward();
      } else {
        controller!.animateWith(spring);
      }
    }
    _preview = null;
    nav?.didStopUserGesture();
  }

  void dragBy(double dy) {
    if (!music.preferences.swipeMinimize ||
        !isCurrent ||
        _preview == _Preview.predictive) {
      return;
    }
    if (_drag == 0 && dy > 0 && _canPreview) _beginPreview(_Preview.drag);
    _drag = math.max(0.0, _drag + dy);
    _updatePreview(1 - _drag / _travel);
  }

  void cancelDrag() {
    _drag = 0;
    if (_preview == _Preview.drag) _finishPreview(pop: false);
  }

  void endDrag(double velocity) {
    if (_preview == _Preview.predictive) return;
    final prefs = music.preferences;
    final commit =
        isCurrent &&
        prefs.swipeMinimize &&
        _drag > 0 &&
        velocity * prefs.sensitivity > -550 &&
        (_drag * prefs.sensitivity >= 90 ||
            velocity * prefs.sensitivity >= 550);
    _drag = 0;
    if (commit) prefs.feedback();
    if (_preview == _Preview.drag) {
      _velocity = -velocity;
      _finishPreview(pop: commit);
    } else if (commit) {
      // A live iframe is never translated, clipped or played offscreen.
      navigator?.maybePop();
    }
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final start = _origin;
    final t = animation.value;
    final size = MediaQuery.sizeOf(context);
    if (reducedMotion || start == null || size.isEmpty) return child;
    final card = Rect.lerp(start, Offset.zero & size, t)!;
    final scale = card.width / size.width;
    final radius = music.preferences.compactMini
        ? start.height / 2
        : AppRadius.xl;
    return Transform.translate(
      offset: card.topLeft,
      child: Transform.scale(
        alignment: Alignment.topLeft,
        scale: scale,
        child: ClipRRect(
          clipBehavior: t == 1 ? Clip.none : Clip.antiAlias,
          clipper: _SheetClipper(card.height / scale, radius * (1 - t) / scale),
          child: Opacity(opacity: (t / .32).clamp(0.0, 1.0), child: child),
        ),
      ),
    );
  }
}

class _SheetClipper extends CustomClipper<RRect> {
  const _SheetClipper(this.height, this.radius);
  final double height;
  final double radius;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Rect.fromLTWH(0, 0, size.width, math.min(size.height, height)),
    Radius.circular(radius),
  );

  @override
  bool shouldReclip(_SheetClipper oldClipper) =>
      height != oldClipper.height || radius != oldClipper.radius;
}

class _PlayerBackObserver with WidgetsBindingObserver {
  _PlayerBackObserver(this.route);
  final MusicPlayerRoute route;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || route._drag > 0 || !route._canPreview) {
      return false;
    }
    route._beginPreview(_Preview.predictive);
    if (backEvent.progress > 0) handleUpdateBackGestureProgress(backEvent);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      route._updatePreview(1 - backEvent.progress);

  @override
  void handleCancelBackGesture() => route._finishPreview(pop: false);

  @override
  void handleCommitBackGesture() => route._finishPreview(pop: true);
}
