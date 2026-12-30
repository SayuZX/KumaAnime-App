import 'dart:math' as math;

import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatMiniMap.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'location_copy.dart';

class NChatLocationMap extends StatefulWidget {
  const NChatLocationMap({
    super.key,
    this.point,
    this.current,
    this.avatar,
    this.onPin,
    this.onRecenter,
    this.preview = false,
    this.dark,
  });

  final NChatLocationData? point, current;
  final Widget? avatar;
  final ValueChanged<NChatLocationData>? onPin;
  final VoidCallback? onRecenter;
  final bool preview;
  final bool? dark;

  @override
  State<NChatLocationMap> createState() => _NChatLocationMapState();
}

class _NChatLocationMapState extends State<NChatLocationMap> {
  static const _world = NChatLocationData(latitude: 0, longitude: 0);
  late int _zoom = widget.point == null ? 2 : 16;
  int _initialZoom = 0;
  NChatLocationData? _free;
  int _revision = 0;
  Offset _from = Offset.zero;

  @override
  void didUpdateWidget(NChatLocationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.point;
    final next = widget.point;
    if (next == null || old == next) return;
    if (old == null && next.accuracy != null) _zoom = 16;
    if (widget.onPin == null && old != null) {
      final distance =
          projectLocation(old, _zoom) - projectLocation(next, _zoom);
      final world = 256.0 * (1 << _zoom);
      final offset = Offset(
        (distance.dx + world / 2) % world - world / 2,
        distance.dy,
      );
      _from = offset.distance > 64 ? offset * (64 / offset.distance) : offset;
      _revision++;
    }
  }

  NChatLocationData get _center => _free ?? widget.point ?? _world;

  void _move(Offset delta) {
    final next = panLocation(_center, _zoom, delta);
    if (widget.onPin case final select?) {
      select(next);
    } else {
      setState(() => _free = next);
    }
  }

  void _setZoom(int next) {
    final zoom = next.clamp(2, 19);
    if (zoom != _zoom) setState(() => _zoom = zoom);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final reduced =
        MediaQuery.disableAnimationsOf(context) || NChatTokens.reduceMotion;
    final pin = widget.point == null
        ? const SizedBox.shrink()
        : NChatMapPin(child: widget.avatar);
    final layer = NChatMiniMap(
      center: _center,
      zoom: _zoom,
      dark: widget.dark,
      current: widget.current,
      markerAt: widget.point,
      marker: _from == Offset.zero || reduced
          ? pin
          : TweenAnimationBuilder<Offset>(
              key: ValueKey(_revision),
              duration: NChatTokens.slow,
              curve: AppAnimations.curve,
              tween: Tween(begin: _from, end: Offset.zero),
              builder: (_, offset, child) =>
                  Transform.translate(offset: offset, child: child),
              child: pin,
            ),
    );
    if (widget.preview) return layer;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) => _initialZoom = _zoom,
            onScaleUpdate: (details) {
              if (details.scale > 0)
                _setZoom(
                  _initialZoom + (math.log(details.scale) / math.ln2).round(),
                );
              if (details.focalPointDelta != Offset.zero)
                _move(details.focalPointDelta);
            },
            onTapUp: widget.onPin == null
                ? null
                : (details) => _move(
                    box.biggest.center(Offset.zero) - details.localPosition,
                  ),
            onDoubleTap: () => _setZoom(_zoom + 1),
            child: layer,
          ),
          PositionedDirectional(
            end: AppSpacing.sm,
            top: AppSpacing.sm,
            child: Material(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              color: colors.layer,
              child: Flex(
                direction: box.maxHeight < AppSpacing.touchTarget * 4
                    ? Axis.horizontal
                    : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    icon: AppIcons.add01,
                    tooltip: loc.locationZoomIn,
                    onPressed: _zoom < 19 ? () => _setZoom(_zoom + 1) : null,
                  ),
                  AppIconButton(
                    icon: AppIcons.minusSign,
                    tooltip: loc.locationZoomOut,
                    onPressed: _zoom > 2 ? () => _setZoom(_zoom - 1) : null,
                  ),
                  if (widget.onPin == null || widget.onRecenter != null)
                    AppIconButton(
                      icon: AppIcons.gpsSignal01,
                      tooltip: loc.ncLocationRecenter,
                      color: colors.accent,
                      onPressed: () {
                        setState(() {
                          _free = null;
                          _zoom = 16;
                        });
                        widget.onRecenter?.call();
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
