import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Composites a profile entrance without ever painting over the user's photo
/// or presence. The shield lives on the *effect*, never on the avatar canvas.
class NovaProfileEffectLayer extends StatefulWidget {
  const NovaProfileEffectLayer({super.key, required this.child, this.effect});

  final Widget child;
  final Widget? effect;

  /// Protect a circular photo or indicator. Avatars outside a profile don't
  /// register a target, nor do they allocate a compositing layer.
  static Widget protect(
    BuildContext context,
    Widget child, {
    double outset = 0,
  }) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ProfileScope>();
    if (scope == null || !scope.active) return child;
    return _ProtectedCircle(mask: scope.mask, outset: outset, child: child);
  }

  @override
  State<NovaProfileEffectLayer> createState() => _NovaProfileEffectLayerState();
}

class _NovaProfileEffectLayerState extends State<NovaProfileEffectLayer> {
  final _mask = _PhotoMask();

  @override
  void dispose() {
    _mask.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      _ProfileScope(
        active: widget.effect != null,
        mask: _mask,
        child: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            _mask.moved();
            return false;
          },
          child: widget.child,
        ),
      ),
      if (widget.effect case final effect?)
        Positioned.fill(
          child: IgnorePointer(
            child: Builder(
              builder: (context) => ClipPath(
                clipper: _EffectClipper(context, _mask),
                child: RepaintBoundary(child: effect),
              ),
            ),
          ),
        ),
    ],
  );
}

class _ProfileScope extends InheritedWidget {
  const _ProfileScope({
    required this.active,
    required this.mask,
    required super.child,
  });
  final bool active;
  final _PhotoMask mask;

  @override
  bool updateShouldNotify(_ProfileScope oldWidget) =>
      active != oldWidget.active || mask != oldWidget.mask;
}

class _PhotoMask extends ChangeNotifier {
  final circles = <_CircleBox>{};
  void moved() {
    if (hasListeners) notifyListeners();
  }
}

class _ProtectedCircle extends SingleChildRenderObjectWidget {
  const _ProtectedCircle({
    required this.mask,
    required this.outset,
    required super.child,
  });
  final _PhotoMask mask;
  final double outset;

  @override
  _CircleBox createRenderObject(BuildContext context) =>
      _CircleBox(mask, outset);

  @override
  void updateRenderObject(BuildContext context, _CircleBox renderObject) {
    renderObject
      ..mask = mask
      ..outset = outset;
  }
}

class _CircleBox extends RenderProxyBox {
  _CircleBox(this._mask, this.outset);
  _PhotoMask _mask;
  double outset;

  set mask(_PhotoMask next) {
    if (_mask == next) return;
    if (attached) _unregister();
    _mask = next;
    if (attached) _register();
  }

  void _register() {
    _mask.circles.add(this);
    _mask.moved();
  }

  void _unregister() {
    _mask.circles.remove(this);
    _mask.moved();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _register();
  }

  @override
  void detach() {
    _unregister();
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _mask.moved();
  }
}

class _EffectClipper extends CustomClipper<Path> {
  _EffectClipper(this.viewport, this.mask) : super(reclip: mask);
  final BuildContext viewport;
  final _PhotoMask mask;

  @override
  Path getClip(Size size) {
    final bounds = Offset.zero & size;
    final background = Path()..addRect(bounds);
    if (mask.circles.isEmpty) return background;
    final overlay = viewport.findRenderObject()!;
    final protected = Path();
    for (final circle in mask.circles) {
      if (!circle.hasSize) continue;
      final rect = MatrixUtils.transformRect(
        circle.getTransformTo(overlay),
        (Offset.zero & circle.size).inflate(circle.outset),
      );
      if (bounds.overlaps(rect)) protected.addOval(rect);
    }
    return Path.combine(PathOperation.difference, background, protected);
  }

  @override
  bool shouldReclip(_EffectClipper oldClipper) => true;
}
