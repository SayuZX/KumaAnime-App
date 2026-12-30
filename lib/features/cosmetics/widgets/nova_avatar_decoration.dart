import 'dart:async';

import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/core/ui/media/image_provider.dart';
import 'package:kumaanime/features/profile/nova_default_avatar.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/ui/models/widgets/profile/wraithAvatarDecoration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../animation/cosmetic_art.dart';
import '../animation/cosmetic_frame.dart';
import '../providers/cosmetic_provider.dart';
import '../controllers/decoration_controller.dart';
import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/services/decoration_cache.dart';
import '../../avatar_decoration/widgets/presence_indicator.dart';
import 'nova_profile_effect_layer.dart';

/// [size] is the complete canvas. The photo occupies the central 240 / 288.
class NovaAvatarDecoration extends StatefulWidget {
  const NovaAvatarDecoration({
    super.key,
    this.imageUrl,
    this.decorationId,
    this.size = 48,
    this.animated = true,
    this.showPresence = false,
    this.isOnline = false,
    this.name = '',
    this.ring,
    this.inChat = false,
    this.onProfile = false,
    this.preview = false,
    this.thumbnail = false,
  });

  final String? imageUrl, decorationId;
  final double size;
  final String name;
  final Color? ring;
  final bool animated,
      showPresence,
      isOnline,
      inChat,
      onProfile,
      preview,
      thumbnail;

  @override
  State<NovaAvatarDecoration> createState() => _NovaAvatarDecorationState();
}

class _NovaAvatarDecorationState extends State<NovaAvatarDecoration> {
  final _settings = DecorationController.instance.settings;
  final _cache = DecorationCache.instance;
  final _visibility = UniqueKey();
  final _flags = NChatSettings.instance;
  void _flagsChanged() => setState(() {});
  bool _visible = false, _hover = false;
  Timer? _touch;
  Timer? _stopMotion;
  bool _finished = false;
  int _interaction = 0;

  @override
  void initState() {
    super.initState();
    ProfileDecorationFlags.avatar.addListener(_flagsChanged);
    if (_cache.catalog.isEmpty && widget.decorationId != null)
      unawaited(_load());
  }

  @override
  void didUpdateWidget(NovaAvatarDecoration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.decorationId != widget.decorationId) {
      _touch?.cancel();
      _touch = null;
      _stopMotion?.cancel();
      _stopMotion = null;
      _finished = false;
      if (_cache.catalog.isEmpty && widget.decorationId != null)
        unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      await _cache.load();
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('Avatar manifest: ${error.runtimeType}');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled ||
        AppAnimations.disabled(context)) {
      _finished = true;
    }
  }

  void _visibilityChanged(VisibilityInfo info) {
    final now = !info.visibleBounds.isEmpty;
    if (mounted && now != _visible) {
      setState(() {
        if (!now) _finished = true;
        _visible = now;
      });
    }
  }

  void _activate(int durationMs) {
    _touch?.cancel();
    setState(() {
      _interaction++;
      _finished = false;
      _stopMotion?.cancel();
      _stopMotion = null;
      _touch = Timer(Duration(milliseconds: durationMs.clamp(1, 3000)), () {
        if (mounted) setState(() => _touch = null);
      });
    });
  }

  @override
  void dispose() {
    _touch?.cancel();
    _stopMotion?.cancel();
    VisibilityDetectorController.instance.forget(_visibility);
    ProfileDecorationFlags.avatar.removeListener(_flagsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _settings,
    builder: (context, prefs, _) {
      final show =
          !_flags.flag('disableDecorations') &&
          (widget.preview ||
              (prefs.enabled && (!widget.inChat || prefs.showInChat)));
      final item = show ? _cache.catalog[widget.decorationId] : null;
      final wraith = item?.id == WraithAvatarDecoration.id;
      final remote =
          show && (widget.decorationId?.startsWith('avatar_') ?? false);
      final decorated = item != null || remote;
      final motion = widget.preview ? DecorationMotion.always : prefs.motion;
      final canPlay =
          decorated &&
          widget.animated &&
          !_flags.flag('dataSaver') &&
          !_flags.flag('disableAvatarAnimation') &&
          !widget.inChat &&
          !widget.thumbnail &&
          !prefs.reduceMotion &&
          !prefs.batterySaver &&
          !AppAnimations.disabled(context) &&
          TickerMode.valuesOf(context).enabled &&
          (motion != DecorationMotion.profileOnly || widget.onProfile);
      final interactive = canPlay && motion == DecorationMotion.interaction;
      final trackVisibility = canPlay && Scrollable.maybeOf(context) != null;
      final animate =
          canPlay &&
          (!trackVisibility || _visible) &&
          !_finished &&
          (!interactive || _touch != null || _hover);
      if (animate && wraith) {
        _stopMotion ??= Timer(WraithAvatarDecoration.cycle, () {
          if (mounted) setState(() => _finished = true);
        });
      }
      final size = widget.size;
      final side = !decorated
          ? size
          : wraith
          ? size / 1.5
          : size * 5 / 6;
      final photo = AvatarPhoto(
        imageUrl: widget.imageUrl ?? '',
        name: widget.name,
        ring: decorated || widget.onProfile ? null : widget.ring,
        size: side,
      );
      Widget result = SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (wraith)
              WraithAvatarDecoration(
                size: size,
                animated: animate,
                child: Center(child: photo),
              )
            else ...[
              photo,
              if (remote || item != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: item != null && !animate
                          ? _still(item, widget.thumbnail)
                          : CosmeticProvider(
                              id: widget.decorationId,
                              builder: (context, asset) {
                                if (asset == null ||
                                    asset.slot != DecorationSlot.avatar) {
                                  return item == null
                                      ? const SizedBox.shrink()
                                      : _still(item, false);
                                }
                                return CosmeticArt(
                                  item: asset,
                                  animate: animate,
                                  playId: _interaction,
                                  thumbnail: widget.thumbnail,
                                );
                              },
                            ),
                    ),
                  ),
                ),
            ],
            if (widget.showPresence)
              PresenceIndicator(size: size, isOnline: widget.isOnline),
          ],
        ),
      );
      if (interactive) {
        result = MouseRegion(
          opaque: false,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _activate(item?.durationMs ?? 3000),
            child: result,
          ),
        );
      }
      if (!trackVisibility) return result;
      return VisibilityDetector(
        key: _visibility,
        onVisibilityChanged: _visibilityChanged,
        child: result,
      );
    },
  );
}

Widget _still(DecorationModel item, bool thumbnail) => Image.asset(
  thumbnail ? item.thumbnailAsset : item.staticAsset,
  frameBuilder: CosmeticFrame.avatarFrame,
  fit: BoxFit.contain,
  excludeFromSemantics: true,
  errorBuilder: (_, _, _) =>
      thumbnail ? _still(item, false) : const SizedBox.shrink(),
);

class AvatarPhoto extends StatefulWidget {
  const AvatarPhoto({
    super.key,
    required this.imageUrl,
    required this.name,
    required this.size,
    this.account = true,
    this.ring,
  });
  final String imageUrl, name;
  final bool account;
  final double size;
  final Color? ring;
  @override
  State<AvatarPhoto> createState() => _AvatarPhotoState();
}

class _AvatarPhotoState extends State<AvatarPhoto> {
  late ImageProvider? _image = fluentImageProvider(widget.imageUrl);

  @override
  void didUpdateWidget(AvatarPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.imageUrl != oldWidget.imageUrl)
      _image = fluentImageProvider(widget.imageUrl);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final size = widget.size;
    Widget fallback() {
      final value = widget.imageUrl.trim();
      final emoji = value.isNotEmpty && value.characters.take(2).length == 1;
      if (widget.account && !emoji) {
        return NovaDefaultAvatar(size: size, clip: false);
      }
      return ColoredBox(
        color: palette.isDark
            ? palette.accentSoft
            : palette.scheme.surfaceContainerHighest,
        child: Center(
          child: Text(
            emoji
                ? value
                : (widget.name.isEmpty
                      ? '?'
                      : widget.name.characters.first.toUpperCase()),
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: size * (emoji ? .5 : .4),
              fontWeight: FontWeight.w700,
              color: palette.accent,
            ),
          ),
        ),
      );
    }
    return NovaProfileEffectLayer.protect(
      context,
      RepaintBoundary(
        child: ClipOval(
          child: Container(
            width: size,
            height: size,
            foregroundDecoration: widget.ring == null
                ? null
                : BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: widget.ring!, width: 2),
                  ),
            child: _image == null
                ? fallback()
                : Image(
                    image: ResizeImage.resizeIfNeeded(
                      (size * MediaQuery.devicePixelRatioOf(context))
                          .ceil()
                          .clamp(1, 1024),
                      null,
                      _image!,
                    ),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback(),
                  ),
          ),
        ),
      ),
    );
  }
}
