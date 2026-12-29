import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

/// Telegram-shaped chrome for the media editor. The canvas stays dark neutral so
/// photos read correctly, but the accent follows the user's theme settings.
class TgEditor {
  TgEditor._();

  static const Color bg = Color(0xFF000000);
  static const Color panel = Color(0xE6161618);
  static const Color pill = Color(0x99000000);
  static const Color icon = Colors.white;
  static const Color iconDim = Color(0x8AFFFFFF);
  static const Color divider = Color(0x1FFFFFFF);

  static Color get accent => AppTokens.accent;

  static List<Color> get palette => [
    Colors.white,
    const Color(0xFF000000),
    AppTokens.accent,
    const Color(0xFFFF3B30),
    const Color(0xFFFF9500),
    const Color(0xFFFFCC00),
    const Color(0xFF34C759),
    const Color(0xFF32ADE6),
    const Color(0xFF5856D6),
    const Color(0xFFAF52DE),
    const Color(0xFFFF2D55),
  ];
}

enum EditorTool { none, crop, draw, text, filter, adjust, blur }

enum TextLayerStyle { plain, filled, outlined }

class DrawStroke {
  DrawStroke({
    required this.color,
    required this.width,
    required this.eraser,
    List<Offset>? points,
  }) : points = points ?? <Offset>[];

  final Color color;
  final double width;
  final bool eraser;
  final List<Offset> points;
}

class BlurStroke {
  BlurStroke({required this.radius, List<Offset>? points})
    : points = points ?? <Offset>[];

  final double radius;
  final List<Offset> points;
}

class TextLayer {
  TextLayer({
    required this.id,
    required this.text,
    required this.center,
    this.scale = 1,
    this.rotation = 0,
    this.color = Colors.white,
    this.style = TextLayerStyle.plain,
    this.fontSize = 28,
  });

  final int id;
  String text;
  Offset center;
  double scale;
  double rotation;
  Color color;
  TextLayerStyle style;
  double fontSize;
}

class ImageAdjust {
  double brightness = 0;
  double contrast = 0;
  double saturation = 0;
  double warmth = 0;

  bool get isNeutral =>
      brightness == 0 && contrast == 0 && saturation == 0 && warmth == 0;

  void reset() {
    brightness = 0;
    contrast = 0;
    saturation = 0;
    warmth = 0;
  }
}

class PhotoFilter {
  const PhotoFilter(this.name, this.matrix);

  final String name;
  final List<double> matrix;
}

/// 4x5 colour matrices, composed the same way `ColorFilter.matrix` consumes them.
class ColorMatrices {
  ColorMatrices._();

  static const List<double> identity = <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0,
    0, 0, 1, 0, 0,
    0, 0, 0, 1, 0,
  ];

  static List<double> multiply(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 5; c++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += a[r * 5 + k] * b[k * 5 + c];
        }
        if (c == 4) sum += a[r * 5 + 4];
        out[r * 5 + c] = sum;
      }
    }
    return out;
  }

  static List<double> saturation(double value) {
    final s = (1 + value).clamp(0.0, 3.0);
    const lumR = 0.2126;
    const lumG = 0.7152;
    const lumB = 0.0722;
    final inv = 1 - s;
    final r = lumR * inv;
    final g = lumG * inv;
    final b = lumB * inv;
    return <double>[
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0,
      r, g, b + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  static List<double> brightness(double value) {
    final o = value * 255 * 0.6;
    return <double>[
      1, 0, 0, 0, o, //
      0, 1, 0, 0, o,
      0, 0, 1, 0, o,
      0, 0, 0, 1, 0,
    ];
  }

  static List<double> contrast(double value) {
    final c = (1 + value).clamp(0.0, 3.0);
    final o = 127.5 * (1 - c);
    return <double>[
      c, 0, 0, 0, o, //
      0, c, 0, 0, o,
      0, 0, c, 0, o,
      0, 0, 0, 1, 0,
    ];
  }

  static List<double> warmth(double value) {
    final w = value.clamp(-1.0, 1.0);
    return <double>[
      1 + w * 0.22, 0, 0, 0, 0, //
      0, 1 + w * 0.04, 0, 0, 0,
      0, 0, 1 - w * 0.22, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  static List<double> compose(PhotoFilter filter, ImageAdjust adjust) {
    var m = filter.matrix;
    if (adjust.brightness != 0) {
      m = multiply(brightness(adjust.brightness), m);
    }
    if (adjust.contrast != 0) {
      m = multiply(contrast(adjust.contrast), m);
    }
    if (adjust.saturation != 0) {
      m = multiply(saturation(adjust.saturation), m);
    }
    if (adjust.warmth != 0) {
      m = multiply(warmth(adjust.warmth), m);
    }
    return m;
  }
}

const List<PhotoFilter> kPhotoFilters = <PhotoFilter>[
  PhotoFilter('Original', ColorMatrices.identity),
  PhotoFilter('Vivid', <double>[
    1.15, -0.05, -0.05, 0, 6, //
    -0.05, 1.15, -0.05, 0, 6,
    -0.05, -0.05, 1.15, 0, 6,
    0, 0, 0, 1, 0,
  ]),
  PhotoFilter('Warm', <double>[
    1.18, 0.02, 0, 0, 4, //
    0.02, 1.04, 0, 0, 2,
    0, 0, 0.86, 0, 0,
    0, 0, 0, 1, 0,
  ]),
  PhotoFilter('Cool', <double>[
    0.88, 0, 0.04, 0, 0, //
    0, 1.0, 0.04, 0, 2,
    0.04, 0.02, 1.18, 0, 6,
    0, 0, 0, 1, 0,
  ]),
  PhotoFilter('Mono', <double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]),
  PhotoFilter('Sepia', <double>[
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0,
    0.272, 0.534, 0.131, 0, 0,
    0, 0, 0, 1, 0,
  ]),
  PhotoFilter('Fade', <double>[
    0.86, 0.02, 0.02, 0, 26, //
    0.02, 0.86, 0.02, 0, 26,
    0.02, 0.02, 0.86, 0, 26,
    0, 0, 0, 1, 0,
  ]),
  PhotoFilter('Noir', <double>[
    0.28, 0.82, 0.10, 0, -22, //
    0.28, 0.82, 0.10, 0, -22,
    0.28, 0.82, 0.10, 0, -22,
    0, 0, 0, 1, 0,
  ]),
];

/// Paints freehand strokes stored in normalised (0..1) canvas coordinates.
class StrokePainter extends CustomPainter {
  StrokePainter(this.strokes);

  final List<DrawStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    if (strokes.isEmpty) return;
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.width * size.shortestSide
        ..color = stroke.eraser ? Colors.transparent : stroke.color
        ..blendMode = stroke.eraser ? BlendMode.clear : BlendMode.srcOver;

      final path = Path();
      final first = _toLocal(stroke.points.first, size);
      path.moveTo(first.dx, first.dy);
      if (stroke.points.length == 1) {
        path.lineTo(first.dx + 0.01, first.dy);
      } else {
        for (var i = 1; i < stroke.points.length; i++) {
          final p = _toLocal(stroke.points[i], size);
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  static Offset _toLocal(Offset n, Size size) =>
      Offset(n.dx * size.width, n.dy * size.height);

  @override
  bool shouldRepaint(StrokePainter oldDelegate) => true;
}

/// Builds the reveal mask for the blur layer as a union of circles along each
/// blur stroke — cheap to compute and close enough to a real brush mask.
class BlurMaskClipper extends CustomClipper<Path> {
  BlurMaskClipper(this.strokes);

  final List<BlurStroke> strokes;

  @override
  Path getClip(Size size) {
    final path = Path();
    for (final stroke in strokes) {
      final radius = stroke.radius * size.shortestSide;
      for (final point in stroke.points) {
        path.addOval(
          Rect.fromCircle(
            center: Offset(point.dx * size.width, point.dy * size.height),
            radius: radius,
          ),
        );
      }
    }
    return path;
  }

  @override
  bool shouldReclip(BlurMaskClipper oldClipper) => true;
}

/// Crop overlay: dims everything outside [rect] and draws Telegram-like
/// corner brackets plus a rule-of-thirds grid.
class CropOverlayPainter extends CustomPainter {
  CropOverlayPainter(this.rect);

  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(
      rect.left * size.width,
      rect.top * size.height,
      rect.right * size.width,
      rect.bottom * size.height,
    );

    final dim = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRect(r),
    );
    canvas.drawPath(dim, Paint()..color = const Color(0x99000000));

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0x66FFFFFF);
    for (var i = 1; i < 3; i++) {
      final dx = r.left + r.width * i / 3;
      final dy = r.top + r.height * i / 3;
      canvas.drawLine(Offset(dx, r.top), Offset(dx, r.bottom), grid);
      canvas.drawLine(Offset(r.left, dy), Offset(r.right, dy), grid);
    }

    canvas.drawRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xCCFFFFFF),
    );

    final corner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    const len = 20.0;
    void bracket(Offset o, double sx, double sy) {
      canvas.drawLine(o, o.translate(len * sx, 0), corner);
      canvas.drawLine(o, o.translate(0, len * sy), corner);
    }

    bracket(r.topLeft, 1, 1);
    bracket(r.topRight, -1, 1);
    bracket(r.bottomLeft, 1, -1);
    bracket(r.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(CropOverlayPainter oldDelegate) =>
      oldDelegate.rect != rect;
}

/// Result handed back to the chat page after editing.
class MediaEditorResult {
  const MediaEditorResult({
    required this.path,
    required this.caption,
    this.original = false,
  });

  final bool original;

  final String path;
  final String caption;
}

/// Shared helper so preview and export agree on the oriented image widget.
Widget orientedImage(ui.Image image, int quarterTurns, bool flipH) {
  Widget child = RawImage(
    image: image,
    fit: BoxFit.fill,
    filterQuality: FilterQuality.medium,
  );
  if (flipH) {
    child = Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()..scaleByDouble(-1.0, 1.0, 1.0, 1.0),
      child: child,
    );
  }
  if (quarterTurns % 4 != 0) {
    child = RotatedBox(quarterTurns: quarterTurns, child: child);
  }
  return child;
}
