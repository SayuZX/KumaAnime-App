import 'dart:async';

import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/core/ui/media/image_provider.dart';
import 'package:kumaanime/features/profile/nova_default_avatar.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/ui/models/widgets/profile/wraithAvatarDecoration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../profile_customization/renderers/avatar_decoration_renderer.dart';
import '../controllers/decoration_controller.dart';
import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/services/decoration_cache.dart';
import '../../avatar_decoration/widgets/presence_indicator.dart';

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
  void _catalogChanged() {
    final id = widget.decorationId;
    if (id != null && id != 'none' && !id.startsWith('avatar_')) _flagsChanged();
  }
  bool _visible = false, _hover = false;
  Timer? _touch;
  Timer? _stopMotion;
  bool _finished = false;
  int _interaction = 0;

  @override
  void initState() {
    super.initState();
    ProfileDecorationFlags.avatar.addListener(_flagsChanged);
    DecorationController.instance.cdn.catalog.addListener(_catalogChanged);
    if (_cache.catalog.isEmpty && widget.decorationId != null)
      unawaited(_load());
    _resolveLegacy();
  }

  @override
  void didUpdateWidget(NovaAvatarDecoration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.decorationId != widget.decorationId) {
      _stop();
      _finished = false;
      if (_cache.catalog.isEmpty && widget.decorationId != null)
        unawaited(_load());
      _resolveLegacy();
    }
  }

  void _resolveLegacy() {
    final id = widget.decorationId;
    if (id != null && id != 'none' && id != 'wraith' && !id.startsWith('avatar_')) {
      unawaited(DecorationController.instance.cdn.refresh());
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

  void _stop() {
    _touch?.cancel();
    _touch = null;
    _stopMotion?.cancel();
    _stopMotion = null;
    _hover = false;
    _finished = true;
  }

  void _visibilityChanged(VisibilityInfo info) {
    final now = !info.visibleBounds.isEmpty;
    if (mounted && now != _visible) {
      setState(() {
        if (!now) _stop();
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
    _stop();
    VisibilityDetectorController.instance.forget(_visibility);
    ProfileDecorationFlags.avatar.removeListener(_flagsChanged);
    DecorationController.instance.cdn.catalog.removeListener(_catalogChanged);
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
      final id = widget.decorationId;
      final source = show && id != null ? DecorationController.instance.cdn.catalog.value[id] : null;
      final remote = show && id != null && (id.startsWith('avatar_') || source?.slot == DecorationSlot.avatar);
      final decorated = item != null || remote;
      final motion = widget.preview ? DecorationMotion.always : prefs.motion;
      final tier = decorated && widget.animated && !widget.thumbnail
          ? NChatPerformance.effectsTier(context)
          : NChatTier.lite;
      final selected = widget.onProfile ||
          widget.preview || motion == DecorationMotion.interaction;
      final canPlay =
          widget.animated && !widget.thumbnail &&
          (tier != NChatTier.lite || (source?.original == true && selected)) &&
          (tier == NChatTier.high || (!wraith && selected)) &&
          !prefs.dataSaver &&
          !_flags.flag('dataSaver') &&
          !_flags.flag('simplifiedChat') &&
          !_flags.flag('disableAnimations') &&
          _flags.number('motionPercent') > 0 &&
          !_flags.flag('disableAvatarAnimation') &&
          (!widget.inChat ||
              (!wraith &&
                  tier == NChatTier.high &&
                  (widget.preview || NChatPerformance.inChat(context)))) &&
          !prefs.reduceMotion &&
          !prefs.batterySaver &&
          !AppAnimations.disabled(context) &&
          NChatPerformance.active(context) &&
          ModalRoute.isCurrentOf(context) != false &&
          (motion != DecorationMotion.profileOnly || widget.onProfile);
      if (!canPlay &&
          ((decorated && !_finished) || _touch != null || _stopMotion != null)) {
        _stop();
      }
      final interactive = canPlay && motion == DecorationMotion.interaction;
      final trackVisibility = canPlay &&
          (!wraith || !_finished || interactive) && Scrollable.maybeOf(context) != null;
      if (!trackVisibility && _visible) {
        VisibilityDetectorController.instance.forget(_visibility);
        _visible = false;
      }
      final animate =
          canPlay &&
          (!trackVisibility || _visible) &&
          (!_finished || !wraith) &&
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
                      child: AvatarDecorationRenderer(
                        id: widget.decorationId!,
                        local: item,
                        animate: animate,
                        playId: _interaction,
                        thumbnail: widget.thumbnail ||
                            (NChatPerformance.inChat(context) &&
                                size * MediaQuery.devicePixelRatioOf(context) <= 144),
                        loadingIndicator: widget.preview && animate
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator.adaptive(
                                  strokeWidth: 2,
                                ),
                              )
                            : null,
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
          onEnter: (_) => setState(() {
            _hover = true;
            _finished = false;
            _interaction++;
          }),
          onExit: (_) => setState(() {
            _hover = false;
            if (_touch == null) {
              _stopMotion?.cancel();
              _stopMotion = null;
            }
          }),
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
      final name = widget.name.trim();
      final split = name.indexOf(RegExp(r'\s+'));
      final initials = name.isEmpty ? '?' : (name.characters.first +
          (split < 0 ? '' : name.substring(split).trimLeft().characters.first)).toUpperCase();
      return ColoredBox(
        color: palette.isDark
            ? palette.accentSoft
            : palette.scheme.surfaceContainerHighest,
        child: Center(
          child: Text(
            emoji ? value : initials,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: size * (emoji ? .5 : split < 0 ? .4 : .34),
              fontWeight: FontWeight.w700,
              color: palette.accent,
            ),
          ),
        ),
      );
    }

    final photo = _image;
    final resolution = photo == null
        ? null
        : ((size * MediaQuery.devicePixelRatioOf(context) / 16).ceil() * 16)
            .clamp(16, 1024);
    return RepaintBoundary(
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
          child: photo == null
              ? fallback()
              : TickerMode(
                  enabled: NChatPerformance.effectsTier(context) != NChatTier.lite &&
                      NChatPerformance.active(context) &&
                      !AppAnimations.disabled(context),
                  child: Image(
                    image: ResizeImage(
                      photo,
                      width: resolution,
                      height: resolution,
                      policy: ResizeImagePolicy.fit,
                    ),
                    fit: BoxFit.cover,
                    frameBuilder: widget.account ? null : (_, child, frame, _) =>
                        frame == null ? fallback() : child,
                    errorBuilder: (_, _, _) => fallback(),
                  ),
                ),
        ),
      ),
    );
  }
}
