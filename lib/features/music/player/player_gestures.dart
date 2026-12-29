part of '../../../ui/pages/music/musicFullPlayer.dart';

/// Only the header, cover and track info opt in. The seek bar, video, lyrics
/// and reorderable queue keep their own gesture arenas.
class _PlayerGestures extends StatefulWidget {
  const _PlayerGestures({
    required this.music,
    required this.openQueue,
    required this.child,
    this.track,
  });

  final MusicController music;
  final MusicTrack? track;
  final VoidCallback openQueue;
  final Widget child;

  @override
  State<_PlayerGestures> createState() => _PlayerGesturesState();
}

class _PlayerGesturesState extends State<_PlayerGestures> {
  Offset _drag = Offset.zero;
  MusicPlayerRoute? _closing;
  bool _dragging = false;

  @override
  void dispose() {
    final closing = _closing;
    if (closing != null) {
      // Rotation or a pane swap can remove the recognizer before pointer up.
      WidgetsBinding.instance.addPostFrameCallback((_) => closing.cancelDrag());
    }
    super.dispose();
  }

  void _start(DragStartDetails details) {
    final route = ModalRoute.of(context);
    _dragging =
        route == null || (route.isCurrent && !route.popGestureInProgress);
  }

  void _cancel() {
    _dragging = false;
    _closing?.cancelDrag();
    _closing = null;
    if (_drag != Offset.zero && mounted) setState(() => _drag = Offset.zero);
  }

  void _update(DragUpdateDetails details) {
    if (!_dragging) return;
    final prefs = widget.music.preferences;
    final previous = _drag;
    final next = previous + details.delta;
    if (next.dy > 0 && prefs.swipeMinimize) {
      final route = ModalRoute.of(context);
      if (route is MusicPlayerRoute) {
        _closing = route;
        route.dragBy(next.dy - math.max(0, previous.dy));
      }
    } else if (_closing != null) {
      _closing!.cancelDrag();
      _closing = null;
    }
    if (widget.track != null &&
        (next.dx != 0 || previous.dx != 0 || next.dy < 0 || previous.dy < 0)) {
      setState(() => _drag = next);
    } else {
      _drag = next;
    }
  }

  void _finish(DragEndDetails details) {
    if (!_dragging) return;
    if (ModalRoute.of(context)?.isCurrent == false) {
      _cancel();
      return;
    }
    _dragging = false;
    final drag = _drag;
    final route = _closing;
    _closing = null;
    setState(() => _drag = Offset.zero);
    final music = widget.music;
    final prefs = music.preferences;
    final velocity = details.primaryVelocity ?? 0;
    bool committed(double travel, double limit) =>
        travel.abs() * prefs.sensitivity >= limit ||
        (travel.sign == velocity.sign &&
            velocity.abs() * prefs.sensitivity >= 550);
    if (route != null) {
      route.endDrag(velocity);
    } else if (drag.dy > 0 && prefs.swipeMinimize && committed(drag.dy, 90)) {
      music.preferences.feedback();
      Navigator.of(context).maybePop();
    } else if (drag.dy < 0 && prefs.swipeQueue && committed(drag.dy, 64)) {
      widget.openQueue();
    } else if (drag.dx != 0 &&
        prefs.swipeTracks &&
        music.queue.length > 1 &&
        committed(drag.dx, 56)) {
      prefs.feedback();
      if (drag.dx < 0) {
        music.next();
      } else {
        music.previous();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.music.preferences;
    final track = widget.track;
    final reduced = AppAnimations.disabled(context);
    final multiple = context.select((MusicController m) => m.queue.length > 1);
    return ListenableBuilder(
      listenable: prefs,
      child: widget.child,
      builder: (context, child) {
        final vertical =
            prefs.swipeMinimize ||
            prefs.swipeQueue ||
            (_dragging && _drag.dy != 0);
        final horizontal =
            track != null &&
            ((prefs.swipeTracks && multiple) || (_dragging && _drag.dx != 0));
        final offset = reduced || track == null
            ? Offset.zero
            : Offset(
                (_drag.dx * .55).clamp(-88.0, 88.0),
                prefs.swipeQueue ? (_drag.dy * .3).clamp(-40.0, 0.0) : 0,
              );
        return Listener(
          onPointerCancel: (_) {
            if (mounted && _dragging) _cancel();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: horizontal ? _start : null,
            onHorizontalDragUpdate: horizontal ? _update : null,
            onHorizontalDragEnd: horizontal ? _finish : null,
            onVerticalDragStart: vertical ? _start : null,
            onVerticalDragUpdate: vertical ? _update : null,
            onVerticalDragEnd: vertical ? _finish : null,
            onDoubleTap: track != null && prefs.doubleTapFavorite
                ? () {
                    prefs.feedback();
                    widget.music.favorite(track);
                  }
                : null,
            child: TweenAnimationBuilder<Offset>(
              tween: Tween(end: offset),
              duration: _drag != Offset.zero || reduced
                  ? Duration.zero
                  : AppAnimations.normal,
              curve: AppAnimations.curve,
              builder: (context, value, child) =>
                  Transform.translate(offset: value, child: child),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
