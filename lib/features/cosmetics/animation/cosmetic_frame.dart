import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Draw only the decoration texture. In particular, never sample or filter the
/// underlying profile, and never rewrite a signed CDN asset in the disk cache.
class CosmeticFrame extends StatefulWidget {
  const CosmeticFrame({
    super.key,
    required this.image,
    required this.avatar,
    this.nameplate = false,
  });

  final ui.Image image;
  final bool avatar, nameplate;

  static Widget nameplateFrame(
    BuildContext context,
    Widget child,
    int? frame,
    bool synchronous,
  ) => child is RawImage && child.image != null
      ? CosmeticFrame(image: child.image!, avatar: false, nameplate: true)
      : const SizedBox.shrink();

  static Widget avatarFrame(
    BuildContext context,
    Widget child,
    int? frame,
    bool synchronous,
  ) => _frame(child, true);

  static Widget effectFrame(
    BuildContext context,
    Widget child,
    int? frame,
    bool synchronous,
  ) => _frame(child, false);

  static Widget _frame(Widget child, bool avatar) {
    if (child case RawImage(image: final image?)) {
      return CosmeticFrame(image: image, avatar: avatar);
    }
    return const SizedBox.shrink();
  }

  @override
  State<CosmeticFrame> createState() => _CosmeticFrameState();
}

class _CosmeticFrameState extends State<CosmeticFrame> {
  static final _program = ui.FragmentProgram.fromAsset(
    'shaders/nova_profile_alpha.frag',
  );
  static ui.FragmentProgram? _loaded;
  ui.FragmentShader? _shader;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    final available = _loaded;
    if (available == null) {
      _load();
    } else {
      _shader = available.fragmentShader();
    }
  }

  Future<void> _load() async {
    final ui.FragmentProgram program;
    try {
      program = await _program;
    } on Exception catch (error) {
      // If the engine cannot load the filter, leave the photo unobstructed.
      debugPrint('Cosmetic shader: ${error.runtimeType}');
      if (mounted && widget.nameplate) setState(() => _unavailable = true);
      return;
    }
    _loaded = program;
    if (mounted) setState(() => _shader = program.fragmentShader());
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_unavailable && widget.nameplate) {
      return ShaderMask(
        shaderCallback: const LinearGradient(
          colors: [Color(0x00ffffff), Color(0xb8ffffff)],
        ).createShader,
        blendMode: BlendMode.dstIn,
        child: RawImage(
          image: widget.image,
          alignment: Alignment.centerRight,
          fit: BoxFit.contain,
        ),
      );
    }
    return SizedBox.expand(
      child: CustomPaint(
        painter: _shader == null
            ? null
            : _ForegroundPainter(
                _shader!,
                widget.image,
                widget.avatar,
                widget.nameplate,
              ),
      ),
    );
  }
}

class _ForegroundPainter extends CustomPainter {
  const _ForegroundPainter(
    this.shader,
    this.image,
    this.avatar,
    this.nameplate,
  );
  final ui.FragmentShader shader;
  final ui.Image image;
  final bool avatar, nameplate;

  @override
  void paint(Canvas canvas, Size size) {
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final target = applyBoxFit(BoxFit.contain, source, size).destination;
    if (target.isEmpty) return;
    shader
      ..setFloat(0, target.width)
      ..setFloat(1, target.height)
      ..setFloat(
        2,
        nameplate
            ? -1
            : avatar
            ? 1
            : 0,
      )
      ..setImageSampler(0, image, filterQuality: ui.FilterQuality.low);
    canvas.save();
    canvas.translate(
      (size.width - target.width) * (nameplate ? 1 : .5),
      (size.height - target.height) / 2,
    );
    canvas.drawRect(Offset.zero & target, Paint()..shader = shader);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ForegroundPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.shader != shader ||
      oldDelegate.avatar != avatar ||
      oldDelegate.nameplate != nameplate;
}
