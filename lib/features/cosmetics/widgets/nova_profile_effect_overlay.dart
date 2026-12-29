import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../animation/cosmetic_art.dart';
import '../providers/cosmetic_provider.dart';

/// Wrap the viewport, not the scrollable's children. Changing selections never
/// replaces the profile or triggers a second entrance for the same opening.
class NovaProfileEffectOverlay extends StatefulWidget {
  const NovaProfileEffectOverlay({
    super.key,
    required this.effectId,
    required this.child,
    this.active = true,
    this.playId,
    this.duration = ProfileEffectSettings.maxDuration,
    this.keepFrame = true,
    this.interactive = true,
    this.intensity = 1,
  }) : assert(intensity >= 0 && intensity <= 1);

  final String? effectId;
  final Widget child;
  final bool active, keepFrame, interactive;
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
  bool _suppressed = false;

  @override
  void initState() {
    super.initState();
    ProfileDecorationFlags.effects.addListener(_settingsChanged);
  }

  void _settingsChanged() => setState(() {});

  @override
  void dispose() {
    ProfileDecorationFlags.effects.removeListener(_settingsChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(NovaProfileEffectOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playId != oldWidget.playId ||
        (widget.active && !oldWidget.active)) {
      _openingEffect = null;
      _suppressed = false;
    }
    if (_openingEffect != null && _openingEffect != widget.effectId) {
      _suppressed = true;
    }
    if (!widget.interactive ||
        !widget.active ||
        oldWidget.effectId != widget.effectId) {
      _target = Offset.zero;
    }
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

  @override
  Widget build(BuildContext context) {
    final id = activeDecorationId(widget.effectId ?? 'none');
    final flags = NChatSettings.instance;
    final selected = widget.active && id.startsWith('effect_');
    final enabled =
        !flags.flag('disableProfileEffects') &&
        !flags.flag('disableDecorations');
    if (selected) {
      _openingEffect ??= id;
      if (!enabled ||
          flags.flag('dataSaver') ||
          widget.intensity == 0 ||
          widget.duration <= Duration.zero ||
          !TickerMode.valuesOf(context).enabled ||
          AppAnimations.disabled(context)) {
        _suppressed = true;
      }
    }
    final visible =
        selected &&
        enabled &&
        widget.intensity > 0 &&
        TickerMode.valuesOf(context).enabled;
    final observe = visible && !_suppressed && widget.interactive;
    final duration = _suppressed ? Duration.zero : widget.duration;
    return MouseRegion(
      opaque: false,
      onExit: observe ? _release : null,
      child: Listener(
        onPointerDown: observe ? _point : null,
        onPointerMove: observe ? _point : null,
        onPointerHover: observe ? _point : null,
        onPointerUp: observe ? _release : null,
        onPointerCancel: observe ? _release : null,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (visible && (widget.keepFrame || !_suppressed))
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CosmeticProvider(
                      id: id,
                      builder: (context, item) {
                        if (item == null ||
                            item.slot != DecorationSlot.effect) {
                          return const SizedBox.shrink();
                        }
                        return ClipRect(
                          child: Opacity(
                            opacity: widget.intensity,
                            child: CosmeticArt(
                              item: item,
                              animate: !_suppressed,
                              showStill: widget.keepFrame,
                              playId: widget.playId,
                              duration: duration,
                              parallax: observe ? _parallax : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
