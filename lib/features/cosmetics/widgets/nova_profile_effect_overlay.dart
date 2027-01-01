import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/profile_customization/models/preview_motion.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../profile_customization/renderers/profile_effect_renderer.dart';
import '../animation/cosmetic_art.dart';
import '../controllers/decoration_controller.dart';
import '../services/cosmetic_cdn_service.dart';
import '../providers/cosmetic_provider.dart';
import 'nova_profile_effect_layer.dart';

/// Public profiles own the viewport. Embedded previews own just the profile
/// surface, never the surrounding editor, purchase controls or product copy.
class NovaProfileEffectOverlay extends StatefulWidget {
  const NovaProfileEffectOverlay({
    super.key,
    required this.effectId,
    required this.child,
    this.active = true,
    this.preview = false,
    this.playId,
    this.duration = ProfileEffectSettings.maxDuration,
    this.loadingIndicator,
    this.interactive = true,
    this.intensity = 1,
  }) : assert(intensity >= 0 && intensity <= 1);

  final String? effectId;
  final Widget child;
  final bool active, interactive, preview;
  final Widget? loadingIndicator;
  final Object? playId;
  final Duration duration;
  final double intensity;

  @override
  State<NovaProfileEffectOverlay> createState() =>
      _NovaProfileEffectOverlayState();
}

class _NovaProfileEffectOverlayState extends State<NovaProfileEffectOverlay> {
  Offset _target = Offset.zero;
  String? _openingEffect;
  NChatTier? _openingTier;
  Timer? _stillExpiry;
  bool _suppressed = false;

  @override
  void initState() {
    super.initState();
    ProfileDecorationFlags.effects.addListener(_settingsChanged);
    DecorationController.instance.settings.addListener(_settingsChanged);
    NovaCosmeticCdnService.instance.catalog.addListener(_catalogChanged);
  }

  void _settingsChanged() => setState(() {});

  void _catalogChanged() {
    if (widget.effectId != null && widget.effectId != 'none') _settingsChanged();
  }

  @override
  void dispose() {
    _stillExpiry?.cancel();
    ProfileDecorationFlags.effects.removeListener(_settingsChanged);
    DecorationController.instance.settings.removeListener(_settingsChanged);
    NovaCosmeticCdnService.instance.catalog.removeListener(_catalogChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(NovaProfileEffectOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playId != oldWidget.playId) _reset();
    if (_openingEffect != null &&
        (!widget.active || _openingEffect != widget.effectId)) {
      _suppressed = true;
    }
    if (!widget.interactive ||
        !widget.active ||
        oldWidget.effectId != widget.effectId) {
      _target = Offset.zero;
    }
  }

  void _reset() {
    _stillExpiry?.cancel();
    _stillExpiry = null;
    _target = Offset.zero;
    _openingEffect = null;
    _openingTier = null;
    _suppressed = false;
  }

  void _point(PointerEvent event) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final position = event.localPosition;
    _target = Offset(
      (position.dx / size.width - .5).clamp(-.5, .5) * 10,
      (position.dy / size.height - .5).clamp(-.5, .5) * 10,
    );
  }

  void _release(PointerEvent event) => _target = Offset.zero;
  Offset _parallax() => _target;

  void _finish() {
    if (mounted) setState(() => _suppressed = true);
  }

  @override
  Widget build(BuildContext context) {
    final id = activeDecorationId(widget.effectId ?? 'none');
    final selected = widget.active && id.startsWith('effect_');
    final item = selected ? NovaCosmeticCdnService.instance.catalog.value[id] : null;
    final original = item != null && item.original;
    // A server-confirmed change while the editor covered the account is a new
    // selection. A refresh of the same ID is not a replay request.
    if (original && _openingEffect != null && _openingEffect != id) _reset();
    final active = selected && NChatPerformance.active(context) &&
        ModalRoute.isCurrentOf(context) != false;
    if (_openingEffect != null && (!active || item == null)) _suppressed = true;
    final prefs = DecorationController.instance.preferences;
    final flags = NChatSettings.instance;
    final blocked = active &&
        (widget.intensity == 0 ||
            widget.duration <= Duration.zero ||
            profileMotionDisabled(context, prefs));
    final previewStill = blocked &&
            widget.preview &&
            original &&
            widget.intensity > 0 &&
            prefs.enabled &&
            !flags.flag('disableDecorations') &&
            !flags.flag('disableProfileEffects')
        ? item
        : null;
    if (active && !_suppressed) {
      final tier = NChatPerformance.effectsTier(context);
      // Don't spend a Lite still's lifetime waiting for the manifest. A
      // pending provider may resolve to multi-layer originals on any tier.
      if (item != null || blocked) {
        _openingEffect ??= id;
        _openingTier ??= tier;
        _suppressed = blocked || (!original && tier.index < _openingTier!.index);
      }
    }
    final visible = active && !_suppressed;
    final still = item != null && !original && _openingTier == NChatTier.lite;
    final observe = visible &&
        widget.interactive && _openingTier == NChatTier.high;
    const limited = Duration(seconds: ProfileEffectSettings.minSeconds);
    final duration = _openingTier != NChatTier.high && widget.duration > limited
        ? limited
        : widget.duration;
    // A static entrance is not a persistent veil over the profile text.
    if (visible && still) {
      _stillExpiry ??= Timer(duration, _finish);
    } else {
      _stillExpiry?.cancel();
      _stillExpiry = null;
    }
    return MouseRegion(
      opaque: false,
      onExit: observe ? _release : null,
      child: Listener(
        onPointerDown: observe ? _point : null,
        onPointerMove: observe ? _point : null,
        onPointerHover: observe ? _point : null,
        onPointerUp: observe ? _release : null,
        onPointerCancel: observe ? _release : null,
        child: NovaProfileEffectLayer(
          effect: previewStill != null
              ? Opacity(
                  opacity: widget.intensity,
                  child: CosmeticArt(item: previewStill, thumbnail: true),
                )
              : !visible
              ? null
              : CosmeticProvider(
                  key: ValueKey(widget.playId),
                  id: id,
                  builder: (context, item) {
                    if (item == null || item.slot != DecorationSlot.effect) {
                      return const SizedBox.shrink();
                    }
                    if (still) {
                      return Opacity(
                        opacity: widget.intensity,
                        child: CosmeticArt(item: item, thumbnail: true),
                      );
                    }
                    return ProfileEffectRenderer(
                      item: item,
                      intensity: widget.intensity,
                      playId: widget.playId,
                      duration: item.original ? widget.duration : duration,
                      parallax: observe ? _parallax : null,
                      onFinished: _finish,
                      loadingIndicator: widget.loadingIndicator,
                    );
                  },
                ),
          child: widget.child,
        ),
      ),
    );
  }
}
