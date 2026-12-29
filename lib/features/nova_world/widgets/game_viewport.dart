import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/widgets.dart';

import '../services/game_lifecycle_service.dart';

/// Owns the window only while the game is on top. Padding is delivered to
/// the DOM controls, never applied to the WebGL platform view.
class GameViewport extends StatefulWidget {
  const GameViewport({
    required this.child,
    this.active = true,
    this.onForeground,
    this.onInsets,
    this.onWindowFailure,
    super.key,
  });

  final Widget child;
  final bool active;
  final ValueChanged<bool>? onForeground;
  final ValueChanged<EdgeInsets>? onInsets;
  final VoidCallback? onWindowFailure;

  @override
  State<GameViewport> createState() => _GameViewportState();
}

class _GameViewportState extends State<GameViewport>
    with WidgetsBindingObserver {
  final _window = GameLifecycleService();
  bool _current = false;
  bool _active = false;
  bool _popped = false;
  bool _keyboard = false;
  bool _resumed = false;
  int _revision = 0;
  EdgeInsets? _lastInsets;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resumed =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboard != _keyboard) {
      _keyboard = keyboard;
      _window.keyboardChanged(keyboard);
    }
    _sync();
  }

  @override
  void didUpdateWidget(GameViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final active = widget.active && _current && !_popped;
    if (_active == active) return;
    _active = active;
    if (!active) {
      _revision++;
      widget.onForeground?.call(false);
      unawaited(_window.leave());
    } else if (_resumed) {
      unawaited(_activate());
    } else {
      widget.onForeground?.call(false);
    }
  }

  Future<void> _activate() async {
    final revision = ++_revision;
    final ready = await _window.enter();
    if (!mounted || _revision != revision || !_active || !_resumed) return;
    if (!ready) {
      widget.onWindowFailure?.call();
      return;
    }
    widget.onForeground?.call(true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _resumed) return;
    _resumed = resumed;
    if (!_active) return;
    if (resumed) {
      // The host reapplies edgeToEdge on resume. Queue the game policy after
      // the notification rather than replacing the host's lifecycle handler.
      unawaited(_activate());
    } else {
      _revision++;
      _window.pause();
      widget.onForeground?.call(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _window.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = MediaQuery.of(context);
    final size = metrics.size;
    // Split view and some tablets can reject an orientation request. Keep the
    // WebView state and give it real swapped constraints, not a scaled texture.
    final rotate = widget.active && size.height > size.width;
    final padding = _windowInsets(metrics);
    final insets = rotate ? _horizontal(padding) : padding;
    if (_lastInsets != insets) {
      _lastInsets = insets;
      widget.onInsets?.call(insets);
    }
    final layout = rotate
        ? metrics.copyWith(
            size: Size(size.height, size.width),
            padding: insets,
            viewPadding: insets,
            viewInsets: _horizontal(metrics.viewInsets),
            systemGestureInsets: _horizontal(metrics.systemGestureInsets),
          )
        : metrics;
    return PopScope<Object?>(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _popped = true;
        _sync();
      },
      child: RotatedBox(
        quarterTurns: rotate ? 1 : 0,
        child: MediaQuery(data: layout, child: widget.child),
      ),
    );
  }
}

EdgeInsets _horizontal(EdgeInsets value) =>
    EdgeInsets.fromLTRB(value.top, value.right, value.bottom, value.left);

EdgeInsets _windowInsets(MediaQueryData data) {
  final padding = data.viewPadding;
  final gesture = data.systemGestureInsets;
  var left = math.max(padding.left, gesture.left);
  var right = math.max(padding.right, gesture.right);
  var top = padding.top;
  var bottom = math.max(padding.bottom, gesture.bottom);
  for (final feature in data.displayFeatures) {
    if (feature.type != DisplayFeatureType.cutout) continue;
    final bounds = feature.bounds;
    final size = data.size;
    final dx = math.min(bounds.left, size.width - bounds.right);
    final dy = math.min(bounds.top, size.height - bounds.bottom);
    if (dx < dy || (dx == dy && size.width > size.height)) {
      if (bounds.center.dx < size.width / 2) {
        left = math.max(left, bounds.right);
      } else {
        right = math.max(right, size.width - bounds.left);
      }
    } else if (bounds.center.dy < size.height / 2) {
      top = math.max(top, bounds.bottom);
    } else {
      bottom = math.max(bottom, size.height - bounds.top);
    }
  }
  return EdgeInsets.fromLTRB(left, top, right, bottom);
}
