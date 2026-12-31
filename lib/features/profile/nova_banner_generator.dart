import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/services/artwork_palette_service.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/media/image_provider.dart';
import 'package:kumaanime/core/ui/theme/accent_themes.dart';

import 'nova_default_avatar.dart';

/// Art direction is independent of the viewer's device theme. The profile
/// header supplies its own light/dark scrim for the toolbar and content.
enum NovaBannerPalette {
  lavenderAurora(0xff6557a2, 0xffb59ed8, 0xff94ded6, 0xfff7cfeb),
  midnightIndigo(0xff171f49, 0xff41447a, 0xff598aca, 0xffb29ae4),
  softSakura(0xffa46184, 0xffe3a4bd, 0xffffd6bc, 0xfff4daed),
  oceanMist(0xff315783, 0xff729fc6, 0xff8fe3de, 0xffe0f1ee),
  emeraldGlow(0xff194f57, 0xff40897e, 0xff89d5ad, 0xffdbedb2),
  sunsetPeach(0xff99567c, 0xffdf8984, 0xffffbe89, 0xffffe4b8),
  cosmicPurple(0xff372459, 0xff7152a0, 0xff8d93ea, 0xffefb2eb),
  arcticBlue(0xff415f9a, 0xff85ace3, 0xff9bdbf6, 0xffe9e7ff);

  const NovaBannerPalette(this.shadow, this.base, this.mist, this.glow);

  final int shadow, base, mist, glow;
}

/// Zero means the original account-specific pattern. Only an explicitly
/// applied variation requires a server value; no raster is uploaded.
class NovaBannerGenerator extends StatefulWidget {
  NovaBannerGenerator({
    super.key,
    required String uid,
    required UserProfile profile,
    int? seed,
    String? avatar,
  }) : seed = resolve(uid, seed ?? profile.bannerSeed),
       avatar = avatar ?? profile.avatar,
       accent =
           profile.usernameEffect.colorValue ??
           (profile.themeId > 1 && profile.themeId <= nchatAccentThemeIds.length
               ? nchatAccentThemes[nchatAccentThemeIds[profile.themeId - 1]]!
                     .light
               : null);

  NovaBannerGenerator.space({super.key, required this.accent})
    : seed = NovaBannerPalette.midnightIndigo.index,
      avatar = '';

  final int seed;
  final String avatar;
  final Color? accent;

  static final _random = math.Random();

  static int resolve(String uid, int seed) {
    if (seed > 0) return seed;
    var hash = 5381;
    for (final unit in uid.codeUnits) {
      hash = (hash * 33 ^ unit) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  static NovaBannerPalette palette(int seed) =>
      NovaBannerPalette.values[seed % NovaBannerPalette.values.length];

  static int regenerate(String uid, int previous) {
    final count = NovaBannerPalette.values.length;
    final next = (resolve(uid, previous) + 1) % count;
    final pattern = 1 + _random.nextInt(0x7fffffff ~/ count - 1);
    return pattern * count + next;
  }

  @override
  State<NovaBannerGenerator> createState() => _NovaBannerGeneratorState();
}

class _NovaBannerGeneratorState extends State<NovaBannerGenerator> {
  Color? _dominant;
  final _photoRevision = ValueNotifier(0);

  @override
  void dispose() {
    _photoRevision.value++;
    _photoRevision.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _sample();
  }

  @override
  void didUpdateWidget(NovaBannerGenerator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.avatar != oldWidget.avatar) {
      _photoRevision.value++;
      _sample();
    }
  }

  Future<void> _sample() async {
    _dominant = null;
    final image = fluentImageProvider(widget.avatar);
    if (image == null) return;
    final revision = _photoRevision.value;
    final colors = await ArtworkPaletteService.instance.extractImage(
      image,
      cancel: _photoRevision,
    );
    if (mounted && _photoRevision.value == revision && colors != null) {
      setState(() => _dominant = colors.primary);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _AuroraPainter(widget.seed, widget.accent, _dominant),
      isComplex: true,
      child: const SizedBox.expand(),
    ),
  );
}

class _AuroraPainter extends CustomPainter {
  const _AuroraPainter(this.seed, this.accent, this.dominant);

  final int seed;
  final Color? accent, dominant;

  // One batched draw per tile avoids a shader asset or a noise bitmap.
  static const _tile = 128.0;
  static final _grain = () {
    final random = math.Random(741);
    final points = Float32List(4096);
    for (var i = 0; i < points.length; i++) {
      points[i] = random.nextDouble() * _tile;
    }
    return points;
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    if (area.isEmpty) return;
    final tones = NovaBannerGenerator.palette(seed);
    final shadow = Color(tones.shadow);
    final base = Color(tones.base);
    final mist = Color(tones.mist);
    final glow = Color(tones.glow);
    final edge = accent == null ? shadow : Color.lerp(shadow, accent, .32)!;
    final light = Color.lerp(
      mist,
      dominant ?? NovaDefaultAvatar.vinyl,
      dominant == null ? .13 : .32,
    )!;
    // A fixed integer sequence keeps the shape stable across Dart runtimes.
    var state = seed;
    double unit() {
      state = (state * 48271) % 2147483647;
      return state / 2147483647;
    }

    final paint = Paint();
    canvas.save();
    canvas.clipRect(area);
    canvas.scale(size.width, size.height);
    final mesh = ui.Vertices(
      ui.VertexMode.triangleFan,
      [
        Offset(.32 + .36 * unit(), .27 + .46 * unit()),
        Offset.zero,
        Offset(.2 + .6 * unit(), 0),
        const Offset(1, 0),
        const Offset(1, 1),
        Offset(.2 + .6 * unit(), 1),
        const Offset(0, 1),
        Offset.zero,
      ],
      colors: [base, edge, base, shadow, base, edge, shadow, edge],
    );
    canvas.drawVertices(mesh, BlendMode.srcOver, paint);
    mesh.dispose();
    void pool(Color color, double x, double y, double rx, double ry) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate((unit() - .5) * 1.7);
      canvas.scale(rx, ry);
      paint.shader = ui.Gradient.radial(
        Offset.zero,
        1,
        [
          color,
          color.withValues(alpha: color.a * .68),
          color.withValues(alpha: 0),
        ],
        const [0, .36, 1],
      );
      canvas.drawCircle(Offset.zero, 1, paint);
      canvas.restore();
    }

    pool(light, .08 + unit() * .3, .28 + unit() * .62, .46, .92);
    pool(glow, .55 + unit() * .43, unit() * .7, .5, .88);
    pool(base, .24 + unit() * .38, .82 + unit() * .24, .4, .77);
    pool(mist.withValues(alpha: .8), .84 + unit() * .16, .88, .36, .68);
    pool(glow.withValues(alpha: .6), .22 + unit() * .48, .45, .22, .76);
    canvas.restore();

    paint
      ..shader = null
      ..strokeWidth = .8
      ..color = Colors.white.withValues(alpha: .09);
    canvas.save();
    canvas.clipRect(area);
    for (double x = 0; x < size.width; x += _tile) {
      canvas.save();
      canvas.translate(x, 0);
      for (double y = 0; y < size.height; y += _tile) {
        canvas.drawRawPoints(ui.PointMode.points, _grain, paint);
        canvas.translate(0, _tile);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) =>
      seed != oldDelegate.seed ||
      dominant != oldDelegate.dominant ||
      accent != oldDelegate.accent;
}
