import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/app/featureFlags.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/feedback/shimmer.dart';
import 'package:kumaanime/ui/models/widgets/profile/wraithAvatarDecoration.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/avatar_decoration/widgets/presence_indicator.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_frame.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_avatar_decoration.dart';

class FluentPoster extends StatelessWidget {
  final String? url;
  final double? width;
  final double? height;
  final double radius;
  final BoxFit fit;
  final Alignment alignment;

  const FluentPoster({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.radius = AppRadius.lg,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final explicit = width != null && width!.isFinite && width! > 0;
    final image = SizedBox(
      width: width,
      height: height,
      child: url == null || url!.trim().isEmpty
          ? _placeholder(context)
          : explicit
          ? _network(context, width!)
          : LayoutBuilder(
              builder: (context, box) => _network(context, box.maxWidth),
            ),
    );
    if (radius <= 0) return image;
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: context.appColors.stroke),
        borderRadius: corners,
      ),
      child: ClipRRect(borderRadius: corners, child: image),
    );
  }

  Widget _network(BuildContext context, double logicalWidth) {
    final reduce = AppAnimations.disabled(context);
    final pixels = logicalWidth * MediaQuery.devicePixelRatioOf(context);
    // Quantize resizes to avoid a cache entry for every desktop window width.
    final decodeWidth = pixels.isFinite
        ? ((pixels / 32).ceil() * 32).clamp(32, 2048)
        : 1024;
    return CachedNetworkImage(
      imageUrl: url!,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      memCacheWidth: decodeWidth,
      fadeInDuration: reduce ? Duration.zero : AppAnimations.fast,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) =>
          ShimmerBox(width: width, height: height, radius: 0),
      errorWidget: (context, _, _) => _placeholder(context),
    );
  }

  Widget _placeholder(BuildContext context) => Container(
    width: width,
    height: height,
    color: context.appColors.layerAlt,
    child: Center(
      child: AppIcon(
        AppIcons.image01,
        color: context.appColors.textSub,
        size: AppIconSize.lg,
      ),
    ),
  );
}

class FluentAvatar extends StatefulWidget {
  final String avatar;
  final String name;
  final double size;
  final bool online;
  final Color? ring;
  final String decorationId;
  final String frameId;
  final String? decorationUrl;
  final String? previewDecorationId;

  /// Real Nova identity. Group icons and external profiles have no user ID.
  final String? userId;
  final bool inChat, onProfile, draftPhoto;

  const FluentAvatar({
    super.key,
    required this.avatar,
    required this.name,
    this.size = 48,
    this.online = false,
    this.ring,
    this.decorationId = '',
    this.frameId = '',
    this.decorationUrl,
    this.userId,
    this.inChat = false,
    this.onProfile = false,
    this.draftPhoto = false,
    this.previewDecorationId,
  }) : assert(previewDecorationId == null || (draftPhoto && userId == null));

  @override
  State<FluentAvatar> createState() => _FluentAvatarState();
}

class _FluentAvatarState extends State<FluentAvatar>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _frames = {'gold', 'neon', 'sakura', 'ember'};
  static const _decorations = {
    'ring',
    'glow',
    'crown',
    'leaves',
    'sakura',
    'flame',
    'frost',
    'starlight',
    'butterfly',
    'lightning',
  };

  AnimationController? _controller;
  ValueListenable<UserProfile?>? _profileListenable;
  bool _observingMotion = false;
  bool _dependenciesReady = false;
  final _decorationsController = DecorationController.instance;
  ValueListenable<String?>? _selection;

  UserProfile? get _profile => _profileListenable?.value;
  String get _avatar => _profile?.avatar ?? widget.avatar;
  final _flags = NChatSettings.instance;
  bool get _static =>
      _flags.flag('disableAvatarAnimation') || _flags.flag('dataSaver');
  bool get _showDecorations {
    final prefs = _decorationsController.preferences;
    return !_flags.flag('disableDecorations') &&
        prefs.enabled &&
        (!widget.inChat || prefs.showInChat);
  }

  String? get _selected {
    if (widget.draftPhoto && widget.userId == null) {
      return _showDecorations ? widget.previewDecorationId : null;
    }
    // Remote avatar_* art is only granted by the public selection or an
    // explicit preview. Never resolve a remote ID from message metadata.
    final selected = _selection?.value;
    if (selected == null) return null;
    return activeDecorationId(selected);
  }

  String get _decorationId {
    if (!_showDecorations) return 'none';
    final live = _selected;
    if (live != null) return live;
    final legacy = _profile?.avatarDecorationId ?? widget.decorationId;
    if (legacy == 'wraith' && !_decorationsController.allowLegacyWraith.value)
      return 'none';
    return activeDecorationId(legacy);
  }

  String get _frameId => _profile?.avatarFrameId ?? widget.frameId;
  bool get _wraith =>
      FeatureFlags.wraithAvatarDecorationEnabled &&
      _decorationId == WraithAvatarDecoration.id;
  String get _decorationUrl =>
      _wraith ||
          _selection?.value != null ||
          !_showDecorations ||
          _decorationId.startsWith('avatar_') ||
          widget.decorationId.startsWith('avatar_') ||
          activeDecorationId(widget.decorationId) != widget.decorationId
      ? ''
      : (widget.decorationUrl ?? '');
  bool get _drawDecoration =>
      !_wraith &&
      _decorationUrl.isEmpty &&
      _decorations.contains(_decorationId);
  bool get _drawFrame =>
      !_flags.flag('disableDecorations') && _frames.contains(_frameId);
  bool get _animated => _drawDecoration || _drawFrame;

  @override
  void initState() {
    super.initState();
    _decorationsController.settings.addListener(_settingsChanged);
    ProfileDecorationFlags.avatar.addListener(_settingsChanged);
    _decorationsController.allowLegacyWraith.addListener(_profileChanged);
    _bindProfile();
  }

  void _unbind(String? uid) {
    _profileListenable?.removeListener(_profileChanged);
    _profileListenable = null;
    if (_selection != null) _releaseSelection(uid!);
  }

  void _releaseSelection(String uid) {
    _selection!.removeListener(_profileChanged);
    _decorationsController.selections.release(uid);
    _selection = null;
  }

  void _bindProfile() {
    final uid = widget.userId;
    if (uid == null || !SocialService.validProfileUid(uid)) return;
    if (!widget.draftPhoto) {
      _profileListenable = SocialService.instance.cachedProfileListenable(uid);
      _profileListenable!.addListener(_profileChanged);
    }
    _syncSelection();
  }

  void _syncSelection() {
    final uid = widget.userId;
    if (uid == null || !SocialService.validProfileUid(uid) ||
        _showDecorations == (_selection != null)) {
      return;
    }
    if (_showDecorations) {
      _selection = _decorationsController.selections.retain(uid);
      _selection!.addListener(_profileChanged);
    } else {
      _releaseSelection(uid);
    }
  }

  void _settingsChanged() {
    _syncSelection();
    _profileChanged();
  }

  void _profileChanged() {
    if (!mounted) return;
    _syncMotion();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dependenciesReady = true;
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant FluentAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId || oldWidget.draftPhoto != widget.draftPhoto) {
      _unbind(oldWidget.userId);
      _bindProfile();
    } else if (oldWidget.inChat != widget.inChat) {
      _syncSelection();
    }
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = _controller;
    _syncMotion();
    if (mounted && previous != _controller) setState(() {});
  }

  void _observeMotion(bool observe) {
    if (observe == _observingMotion) return;
    _observingMotion = observe;
    if (observe) {
      WidgetsBinding.instance.addObserver(this);
    } else {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  void _syncMotion() {
    if (!_dependenciesReady) return;
    final reduced =
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false) ||
        AppAnimations.reduce;
    final prefs = _decorationsController.preferences;
    if (widget.inChat ||
        !_animated ||
        _static ||
        reduced ||
        prefs.reduceMotion ||
        prefs.batterySaver ||
        (_selected != null && _selected != 'none')) {
      _observeMotion(false);
      _controller?.dispose();
      _controller = null;
      return;
    }
    _observeMotion(true);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final run = (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        TickerMode.valuesOf(context).enabled;
    if (run) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 3),
      );
      if (!_controller!.isAnimating && !_controller!.isCompleted) {
        _controller!.forward();
      }
    } else {
      _controller?.stop();
    }
  }

  @override
  void dispose() {
    _unbind(widget.userId);
    _decorationsController.settings.removeListener(_settingsChanged);
    ProfileDecorationFlags.avatar.removeListener(_settingsChanged);
    _decorationsController.allowLegacyWraith.removeListener(_profileChanged);
    _observeMotion(false);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _profile?.resolvedName ?? widget.name;
    final selected = _selected;
    if (selected != null && selected != 'none') {
      final avatar = NovaAvatarDecoration(
        key: ValueKey(widget.userId),
        preview: widget.draftPhoto && widget.userId == null,
        imageUrl: _avatar,
        name: name,
        size: widget.size,
        decorationId: selected,
        ring: widget.ring,
        animated: !_static,
        showPresence: widget.online,
        isOnline: widget.online,
        inChat: widget.inChat,
        onProfile: widget.onProfile,
      );
      if (!_drawFrame) return avatar;
      return CustomPaint(
        painter: _FrameEffectPainter(
          id: _frameId,
          baseSize: selected == WraithAvatarDecoration.id
              ? widget.size / 1.5
              : widget.size * 5 / 6,
        ),
        child: avatar,
      );
    }
    final decorated = _wraith || _drawDecoration || _decorationUrl.isNotEmpty;
    final coreSize = decorated
        ? widget.size / (_wraith ? 1.5 : 1.65)
        : _drawFrame
        ? widget.size * 0.78
        : widget.size;
    final photo = Center(
      child: AvatarPhoto(
        imageUrl: _avatar,
        name: name,
        account: widget.userId != null || widget.onProfile,
        size: coreSize,
        ring: decorated || _drawFrame || widget.onProfile ? null : widget.ring,
      ),
    );
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          if (_drawFrame)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _FrameEffectPainter(
                    id: _frameId,
                    animation: _controller,
                    baseSize: coreSize,
                  ),
                ),
              ),
            ),
          if (_wraith)
            WraithAvatarDecoration(
              size: widget.size,
              animated:
                  !widget.inChat &&
                  !_static &&
                  !_decorationsController.preferences.reduceMotion &&
                  !_decorationsController.preferences.batterySaver &&
                  !AppAnimations.disabled(context),
              child: photo,
            )
          else
            photo,
          if (_decorationUrl.isNotEmpty)
            IgnorePointer(
              child: RepaintBoundary(
                child: Image(
                  image: ResizeImage.resizeIfNeeded(
                    (widget.size * MediaQuery.devicePixelRatioOf(context))
                        .ceil()
                        .clamp(1, 1024),
                    null,
                    CachedNetworkImageProvider(_decorationUrl),
                  ),
                  fit: BoxFit.contain,
                  frameBuilder: CosmeticFrame.avatarFrame,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            )
          else if (_drawDecoration)
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DecorationEffectPainter(
                    id: _decorationId,
                    animation: _controller,
                    baseSize: coreSize,
                  ),
                ),
              ),
            ),
          if (widget.online)
            PresenceIndicator(size: widget.size, isOnline: true),
        ],
      ),
    );
  }
}

final _emojiPainters = <(String, double), TextPainter>{};

void _paintEmoji(
  Canvas canvas,
  String glyph,
  Offset pos,
  double fontSize, {
  double scale = 1,
}) {
  final key = (glyph, fontSize);
  var painter = _emojiPainters[key];
  if (painter == null) {
    if (_emojiPainters.length >= 96) {
      _emojiPainters.remove(_emojiPainters.keys.first)?.dispose();
    }
    painter = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _emojiPainters[key] = painter;
  }
  canvas.save();
  canvas.translate(pos.dx, pos.dy);
  canvas.scale(scale);
  painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
  canvas.restore();
}

void _paintSweepRing(
  Canvas canvas,
  Offset center,
  double r,
  List<Color> colors,
  double rotation,
  double width,
) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..shader = SweepGradient(
      colors: colors,
      transform: GradientRotation(rotation * 2 * pi),
    ).createShader(Rect.fromCircle(center: center, radius: r));
  canvas.drawCircle(center, r, paint);
}

void _paintOrbit(
  Canvas canvas,
  Offset center,
  double radius,
  double t,
  int count,
  String glyph,
  double fontSize, {
  double spin = 0.1,
  bool flap = false,
}) {
  for (var i = 0; i < count; i++) {
    final angle = (i / count) * 2 * pi + t * 2 * pi * spin;
    final pos = center + Offset(cos(angle), sin(angle)) * radius;
    final scale = flap ? 0.8 + 0.2 * sin(t * 2 * pi * 3 + i) : 1.0;
    _paintEmoji(canvas, glyph, pos, fontSize, scale: scale);
  }
}

class _FrameEffectPainter extends CustomPainter {
  final String id;
  final Animation<double>? animation;
  double get t => animation?.value ?? 0;
  final double baseSize;

  _FrameEffectPainter({
    required this.id,
    this.animation,
    required this.baseSize,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = min(baseSize / 2 + 2, size.shortestSide / 2 - 2);
    switch (id) {
      case 'gold':
        _paintSweepRing(
          canvas,
          center,
          r,
          const [Color(0xFFFFE29A), Color(0xFFFFA940), Color(0xFFFFE29A)],
          t * 0.2,
          4,
        );
        break;
      case 'neon':
        _paintSweepRing(
          canvas,
          center,
          r,
          const [
            Color(0xFF00F5FF),
            Color(0xFFB026FF),
            Color(0xFF00F5FF),
            Color(0xFF39FF14),
          ],
          t,
          3.5,
        );
        break;
      case 'sakura':
        _paintSweepRing(
          canvas,
          center,
          r,
          const [Color(0xFFFFC1E3), Color(0xFFFFF0F5), Color(0xFFFF8FC7)],
          t * 0.15,
          3.5,
        );
        final orbitRadius = min(r + 4, size.shortestSide / 2 - baseSize * 0.1);
        for (var i = 0; i < 6; i++) {
          final angle = (i / 6) * 2 * pi + t * 2 * pi * 0.1;
          final pos = center + Offset(cos(angle), sin(angle)) * orbitRadius;
          _paintEmoji(canvas, '🌸', pos, baseSize * 0.16);
        }
        break;
      case 'ember':
        final flicker = 0.75 + 0.25 * sin(t * 2 * pi * 3);
        _paintSweepRing(
          canvas,
          center,
          r,
          [
            Color.lerp(
              const Color(0xFFFF5A1F),
              const Color(0xFFFFC24B),
              flicker,
            )!,
            const Color(0xFF7A1E00),
            Color.lerp(
              const Color(0xFFFF5A1F),
              const Color(0xFFFFC24B),
              flicker,
            )!,
          ],
          -t * 0.4,
          4,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _FrameEffectPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.baseSize != baseSize ||
      oldDelegate.id != id;
}

class _DecorationEffectPainter extends CustomPainter {
  final String id;
  final Animation<double>? animation;
  double get t => animation?.value ?? 0;
  final double baseSize;

  _DecorationEffectPainter({
    required this.id,
    this.animation,
    required this.baseSize,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = baseSize / 2;
    final orbitR = r + baseSize * 0.16;
    switch (id) {
      case 'ring':
        _paintSweepRing(
          canvas,
          center,
          r + 3,
          const [Color(0xFF39FF14), Color(0xFF00E0FF), Color(0xFF39FF14)],
          t,
          3.5,
        );
        break;
      case 'glow':
        final pulse = 0.5 + 0.5 * sin(t * 2 * pi);
        final glowPaint = Paint()
          ..color = AppTokens.accent.withValues(alpha: 0.35 + 0.25 * pulse)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.outer,
            baseSize * (.06 + .04 * pulse),
          );
        canvas.drawCircle(center, r, glowPaint);
        break;
      case 'crown':
        final bounce = sin(t * 2 * pi) * baseSize * 0.025;
        _paintEmoji(
          canvas,
          '👑',
          center + Offset(0, -r - baseSize * 0.12 + bounce),
          baseSize * 0.34,
        );
        break;
      case 'leaves':
        _paintOrbit(
          canvas,
          center,
          orbitR,
          t,
          3,
          '🍃',
          baseSize * 0.22,
          spin: 0.15,
        );
        break;
      case 'sakura':
        _paintSweepRing(
          canvas,
          center,
          r + 3,
          const [Color(0xFFFFC1E3), Color(0xFFFFFFFF), Color(0xFFFF8FC7)],
          t * 0.25,
          2.5,
        );
        _paintOrbit(
          canvas,
          center,
          orbitR,
          t,
          5,
          '🌸',
          baseSize * 0.2,
          spin: 0.1,
        );
        break;
      case 'flame':
        final flicker = 0.7 + 0.3 * sin(t * 2 * pi * 4);
        _paintSweepRing(
          canvas,
          center,
          r + 3,
          [
            Color.lerp(
              const Color(0xFFFF7A00),
              const Color(0xFFFFD84B),
              flicker,
            )!,
            const Color(0xFFB30000),
            Color.lerp(
              const Color(0xFFFF7A00),
              const Color(0xFFFFD84B),
              flicker,
            )!,
          ],
          -t * 0.5,
          4,
        );
        _paintOrbit(
          canvas,
          center,
          orbitR,
          t,
          4,
          '🔥',
          baseSize * 0.2,
          spin: -0.3,
        );
        break;
      case 'frost':
        _paintSweepRing(
          canvas,
          center,
          r + 3,
          const [Color(0xFFBEEFFF), Color(0xFFFFFFFF), Color(0xFF7FD8FF)],
          t * 0.12,
          3,
        );
        _paintOrbit(
          canvas,
          center,
          orbitR,
          t,
          5,
          '❄️',
          baseSize * 0.18,
          spin: 0.08,
        );
        break;
      case 'starlight':
        for (var i = 0; i < 6; i++) {
          final twinkle = 0.4 + 0.6 * ((sin(t * 2 * pi + i) + 1) / 2);
          final angle = (i / 6) * 2 * pi + t * 2 * pi * 0.12;
          final pos = center + Offset(cos(angle), sin(angle)) * orbitR;
          _paintEmoji(
            canvas,
            '⭐',
            pos,
            baseSize * 0.22,
            scale: (0.16 * twinkle + 0.06) / 0.22,
          );
        }
        break;
      case 'butterfly':
        _paintOrbit(
          canvas,
          center,
          orbitR,
          t,
          3,
          '🦋',
          baseSize * 0.22,
          spin: 0.22,
          flap: true,
        );
        break;
      case 'lightning':
        final flash = sin(t * 2 * pi * 6) > 0.6 ? 1.0 : 0.3;
        _paintSweepRing(
          canvas,
          center,
          r + 3,
          [
            const Color(0xFFFFF176).withValues(alpha: flash),
            const Color(0xFF3D5AFE),
            const Color(0xFFFFF176).withValues(alpha: flash),
          ],
          t * 0.6,
          3,
        );
        _paintOrbit(
          canvas,
          center,
          orbitR,
          t,
          3,
          '⚡',
          baseSize * 0.2,
          spin: 0.4,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _DecorationEffectPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.baseSize != baseSize ||
      oldDelegate.id != id;
}
