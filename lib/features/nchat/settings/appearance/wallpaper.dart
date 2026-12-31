import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaEventContext;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../controllers/settings.dart';
import 'appearance_config.dart';
import 'appearance_look.dart';
import 'gallery.dart';

bool _allowMotion(BuildContext context, NChatLook look, NChatTier tier) =>
    tier != NChatTier.lite &&
    look.animationIntensity > 0 &&
    !look.dataSaver &&
    !AppAnimations.disabled(context) &&
    !MediaQuery.accessibleNavigationOf(context);

class NChatBackdrop extends StatefulWidget {
  const NChatBackdrop({super.key, required this.child, this.gallery});
  final Widget child;
  final Uint8List? gallery;

  @override
  State<NChatBackdrop> createState() => _BackdropState();
}

class _BackdropState extends State<NChatBackdrop> {
  final _offset = ValueNotifier<double>(0);

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  bool _scroll(ScrollUpdateNotification event) {
    if (event.depth == 0 && event.metrics.axis == Axis.vertical) {
      _offset.value = math.sin(
        event.metrics.pixels / NChatTokens.previewHeight,
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final look = NChatLook.of(context);
    final motion = _allowMotion(context, look, NChatPerformance.watch(context));
    final parallax = motion && look.paper<bool>('parallax');
    Widget wallpaper = WallpaperSurface(
      key: ValueKey((
        look.paperId,
        look.darkPaper,
        look.paper<String>('art'),
        widget.gallery,
      )),
      look: look,
      gallery: widget.gallery,
    );
    if (motion) {
      wallpaper = TickerMode(
        enabled: NChatPerformance.active(context) &&
            ModalRoute.isCurrentOf(context) != false,
        child: AnimatedSwitcher(duration: look.duration, child: wallpaper),
      );
    }
    if (parallax) {
      wallpaper = ValueListenableBuilder<double>(
        valueListenable: _offset,
        child: wallpaper,
        builder: (context, offset, child) => Transform.translate(
          offset: Offset(
            0,
            offset * NChatTokens.parallaxTravel * look.animationIntensity / 100,
          ),
          child: child,
        ),
      );
    }
    return ColoredBox(
      color: look.background,
      child: ClipRect(
        child: Stack(
          children: [
            Positioned.fill(
              top: parallax ? -NChatTokens.parallaxTravel : 0,
              bottom: parallax ? -NChatTokens.parallaxTravel : 0,
              child: ExcludeSemantics(child: IgnorePointer(child: wallpaper)),
            ),
            NotificationListener<ScrollUpdateNotification>(
              onNotification: parallax ? _scroll : null,
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

class WallpaperSurface extends StatelessWidget {
  const WallpaperSurface({
    super.key,
    required this.look,
    this.id,
    this.gallery,
  });
  final NChatLook look;
  final String? id;
  final Uint8List? gallery;

  @override
  Widget build(BuildContext context) {
    final kind = id ?? look.paperId;
    final thumbnail = id != null;
    final colors = look.colors;
    final angle = look.paper<int>('direction') * math.pi / 180;
    final axis = Alignment(math.sin(angle), math.cos(angle));
    final painted = const {
      'gradient',
      'abstract',
      'nature',
      'minimal',
      'dynamic',
      'seasonal',
    }.contains(kind);
    final candidate = kind == 'seasonal' ? context.eventDecoration : null;
    final event = candidate?.bannerOnly == true ? null : candidate;
    final start = look.color(
      look.paperKey('start'),
      painted ? colors.accentSoft : look.background,
    );
    final end = look.color(
      look.paperKey('end'),
      colors.tint(
        event?.color ?? (kind == 'nature' ? colors.success : colors.iris),
      ),
    );
    final motif = switch (kind) {
      'abstract' => 'glow',
      'minimal' => 'waves',
      'seasonal' => 'sakura',
      'dynamic' => 'glow',
      _ => kind,
    };
    final wallpaper = <Widget>[];
    final tier = NChatPerformance.watch(context);
    final cap = thumbnail
        ? NChatTokens.wallpaperThumbnailPixels
        : look.dataSaver || tier == NChatTier.lite
        ? NChatTokens.wallpaperCompactPixels
        : tier == NChatTier.balanced
        ? 1080
        : NChatTokens.wallpaperPixels;
    int decodeSize() {
      final side = thumbnail
          ? NChatTokens.wallpaperThumbnail
          : MediaQuery.sizeOf(context).longestSide;
      final physical = side * MediaQuery.devicePixelRatioOf(context);
      return ((physical / 128).ceil() * 128).clamp(128, cap);
    }
    final alignment = Alignment(
      look.paper<int>('x') / 100,
      look.paper<int>('y') / 100,
    );
    final localFile = kind == 'gallery'
        ? look.get<String>(look.darkPaper ? 'galleryDarkPath' : 'galleryPath')
        : '';
    final skin = painted && !look.dataSaver
        ? ResourceScope.file('nchat', 'wallpapers/$kind.webp')
        : null;
    final drift = kind == 'dynamic' && tier == NChatTier.high;
    final image = skin != null || kind == 'anime' || event?.artwork != null;
    final motion = !thumbnail &&
        (drift || image) &&
        _allowMotion(context, look, tier) &&
        (kind != 'seasonal' || context.animateEvent);
    if (kind == 'gallery' && gallery == null && localFile.isEmpty) {
      wallpaper.add(
        NChatWallpaper.pattern('dots', look.accent.withValues(alpha: .06)),
      );
    } else if (kind == 'gallery' || kind == 'anime') {
      wallpaper.add(
        _WallpaperImage(
          url: kind == 'anime' ? look.paper<String>('art') : '',
          filename: localFile,
          bytes: kind == 'gallery' ? gallery : null,
          owner: NChatSettings.instance.owner,
          pixels: decodeSize(),
          alignment: alignment,
        ),
      );
    } else if (skin != null) {
      wallpaper.add(_image(FileImage(skin), decodeSize(), alignment));
    } else if (event?.artwork != null && !look.dataSaver) {
      wallpaper.add(_image(
        CachedNetworkImageProvider(
          event!.artwork!.toString(),
          maxWidth: cap,
          maxHeight: cap,
        ),
        decodeSize(),
        alignment,
      ));
    } else if (kind == 'nature') {
      wallpaper.add(CustomPaint(painter: _Hills(colors.success, colors.peach)));
    }
    if (motif != 'none' &&
        look.paper<int>('pattern') > 0 &&
        NChatWallpaper.ids.contains(motif)) {
      final ink =
          (kind == 'seasonal' ? event?.color ?? colors.peach : look.accent)
              .withValues(alpha: look.paper<int>('pattern') / 100);
      wallpaper.add(NChatWallpaper.pattern(motif, ink));
    }
    Widget result = DecoratedBox(
      decoration: BoxDecoration(
        color: kind == 'solid' ? start : look.background,
        gradient: painted
            ? LinearGradient(begin: -axis, end: axis, colors: [start, end])
            : null,
      ),
      child: Stack(fit: StackFit.expand, children: wallpaper),
    );
    if (!thumbnail && !look.simple) {
      final zoom = look.paper<int>('zoom') / 100;
      if (zoom != 1)
        result = Transform.scale(
          scale: zoom,
          alignment: alignment,
          child: result,
        );
      final saturation = look.paper<int>('saturation') / 100;
      final brightness = look.paper<int>('brightness') / 100;
      if (brightness != 1 || saturation != 1) {
        final inverse = (1 - saturation) * brightness;
        final red = .2126 * inverse;
        final green = .7152 * inverse;
        final blue = .0722 * inverse;
        final diagonal = saturation * brightness;
        result = ColorFiltered(
          colorFilter: ColorFilter.matrix([
            red + diagonal,
            green,
            blue,
            0,
            0,
            red,
            green + diagonal,
            blue,
            0,
            0,
            red,
            green,
            blue + diagonal,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
          ]),
          child: result,
        );
      }
      final sigma = look.paper<int>('blur').clamp(0, switch (tier) {
        NChatTier.lite => 0,
        NChatTier.balanced => 4,
        NChatTier.high => 16,
      }).toDouble();
      if (!look.noBlur && sigma > 0) {
        result = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: TileMode.clamp,
          ),
          child: result,
        );
      }
      final darkness = look.paper<int>('dim');
      if (darkness > 0)
        result = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: darkness / 100),
          ),
          child: result,
        );
    }
    // Move the cached, already filtered layer instead of blurring every frame.
    if (motion) {
      result = _WallpaperMotion(
        drift: drift ? look.animationIntensity : 0,
        child: drift ? RepaintBoundary(child: result) : result,
      );
    } else if (image) {
      result = TickerMode(enabled: false, child: result);
    }
    return RepaintBoundary(child: ClipRect(child: result));
  }
}

Widget _image(
  ImageProvider provider,
  int pixels,
  Alignment alignment, {
  Widget? fallback,
}) => Image(
  image: ResizeImage(
    provider,
    width: pixels,
    height: pixels,
    policy: ResizeImagePolicy.fit,
  ),
  fit: BoxFit.cover,
  alignment: alignment,
  errorBuilder: (_, _, _) => fallback ?? const SizedBox.expand(),
);

class _WallpaperImage extends StatefulWidget {
  const _WallpaperImage({
    required this.url,
    required this.filename,
    required this.owner,
    required this.bytes,
    required this.pixels,
    required this.alignment,
  });
  final String url;
  final String filename;
  final String? owner;
  final Uint8List? bytes;
  final int pixels;
  final Alignment alignment;

  @override
  State<_WallpaperImage> createState() => _WallpaperImageState();
}

class _WallpaperImageState extends State<_WallpaperImage> {
  late Future<File?> _file = GalleryWallpaper.file(
    widget.filename,
    widget.owner,
  );

  @override
  void didUpdateWidget(_WallpaperImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filename != oldWidget.filename ||
        widget.owner != oldWidget.owner) {
      _file = GalleryWallpaper.file(widget.filename, widget.owner);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: AppIcon(
        AppIcons.imageNotFound01,
        color: context.appColors.textSub,
      ),
    );
    Widget show(ImageProvider provider) => _image(
      provider,
      widget.pixels,
      widget.alignment,
      fallback: fallback,
    );
    if (AppearanceConfig.validArt(widget.url)) {
      return show(CachedNetworkImageProvider(
        widget.url,
        maxWidth: widget.pixels,
        maxHeight: widget.pixels,
      ));
    }
    if (widget.bytes != null) return show(MemoryImage(widget.bytes!));
    return FutureBuilder<File?>(
      key: ValueKey((widget.filename, widget.owner)),
      future: _file,
      builder: (context, result) {
        if (result.connectionState != ConnectionState.done)
          return const SizedBox.expand();
        final file = result.data;
        if (file == null) return fallback;
        return show(FileImage(file));
      },
    );
  }
}

class _WallpaperMotion extends StatefulWidget {
  const _WallpaperMotion({required this.drift, required this.child});
  final int drift;
  final Widget child;
  @override
  State<_WallpaperMotion> createState() => _WallpaperMotionState();
}

class _WallpaperMotionState extends State<_WallpaperMotion>
    with SingleTickerProviderStateMixin {
  final _visibility = UniqueKey();
  bool _visible = false;
  AnimationController? _motion;

  @override
  void dispose() {
    VisibilityDetectorController.instance.forget(_visibility);
    _motion?.dispose();
    super.dispose();
  }

  void _visibilityChanged(VisibilityInfo info) {
    final visible = !info.visibleBounds.isEmpty;
    if (mounted && visible != _visible) setState(() => _visible = visible);
  }

  @override
  Widget build(BuildContext context) {
    final active = _visible && NChatPerformance.active(context) &&
        ModalRoute.isCurrentOf(context) != false;
    if (!active || widget.drift == 0) {
      _motion?.stop();
    } else {
      final motion = _motion ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 16),
      );
      if (!motion.isAnimating) motion.repeat(reverse: true);
    }
    final motion = _motion;
    return VisibilityDetector(
      key: _visibility,
      onVisibilityChanged: _visibilityChanged,
      child: TickerMode(
        enabled: active,
        child: motion == null || widget.drift == 0
            ? widget.child
            : AnimatedBuilder(
                animation: motion,
                child: widget.child,
                builder: (context, child) => Transform.scale(
                  scale: 1 + widget.drift / 250,
                  alignment: Alignment(motion.value * 2 - 1, 1 - motion.value * 2),
                  child: child,
                ),
              ),
      ),
    );
  }
}

class _Hills extends CustomPainter {
  const _Hills(this.ink, this.sun);
  final Color ink;
  final Color sun;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = sun.withValues(alpha: .48);
    canvas.drawCircle(
      Offset(size.width * .73, size.height * .25),
      size.shortestSide * .09,
      paint,
    );
    for (var i = 0; i < 4; i++) {
      final y = size.height * (.44 + .13 * i);
      final sign = i.isOdd ? 1 : -1;
      final path = Path()
        ..moveTo(0, y)
        ..cubicTo(
          size.width * .38,
          y - size.height * .32 * sign,
          size.width * .72,
          y + size.height * .25 * sign,
          size.width,
          y,
        )
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(
        path,
        paint..color = ink.withValues(alpha: .12 + i * .04),
      );
    }
  }

  @override
  bool shouldRepaint(_Hills oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.sun != sun;
}
