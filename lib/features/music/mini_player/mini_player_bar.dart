import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/services/artwork_palette_service.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/widgets/music_play_glyph.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

part 'mini_controls.dart';

class MiniPlayerBar extends StatefulWidget {
  const MiniPlayerBar({
    super.key,
    required this.surface,
    required this.track,
    required this.onExpand,
  });

  final GlobalKey surface;
  final MusicTrack track;
  final ValueChanged<double> onExpand;

  @override
  State<MiniPlayerBar> createState() => _MiniPlayerBarState();
}

class _MiniPlayerBarState extends State<MiniPlayerBar>
    with SingleTickerProviderStateMixin {
  late final _offset = AnimationController.unbounded(vsync: this);
  bool _horizontal = false;
  bool _dragging = false;
  bool? _opening;
  double _travel = 0;
  double _restHeight = 0;
  double _openDistance = 90;
  static const _verticalInset = 2.0;

  @override
  void didUpdateWidget(MiniPlayerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track != widget.track && _dragging) _settle();
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _start(bool horizontal) {
    _dragging = true;
    _horizontal = horizontal;
    _opening = null;
    _travel = 0;
    _offset.value = 0;
    if (horizontal) return;
    final box = context.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset.zero).dy;
    _restHeight = math.max(0.0, box.size.height - 2 * _verticalInset);
    _openDistance = top > 0 ? math.min(90.0, top / 4) : 90;
  }

  void _move(DragUpdateDetails details) {
    if (!_dragging) return;
    _travel += details.primaryDelta!;
    // Returning a lifted bar to the dock must never turn into a stop.
    if (!_horizontal && _travel != 0) {
      _opening ??= _travel < 0;
      _travel = _opening! ? math.min(0.0, _travel) : math.max(0.0, _travel);
    }
    if (AppAnimations.disabled(context)) return;
    if (_horizontal) {
      _offset.value = (_travel * .6).clamp(-96.0, 96.0);
    } else {
      final dismiss = context.read<MusicController>().preferences.swipeMinimize;
      _offset.value = _travel.clamp(
        -MediaQuery.sizeOf(context).height * .55,
        dismiss ? 96.0 : 0.0,
      );
    }
  }

  void _settle() {
    _dragging = false;
    _travel = 0;
    if (_horizontal) {
      final music = context.read<MusicController>();
      if (!music.preferences.swipeTracks || music.queue.length < 2) {
        setState(() => _horizontal = false);
        _offset.value = 0;
        return;
      }
    }
    if (_offset.value == 0 && !_offset.isAnimating) return;
    if (AppAnimations.disabled(context)) {
      _offset.value = 0;
      return;
    }
    _offset.animateWith(
      SpringSimulation(
        SpringDescription.withDampingRatio(mass: 1, stiffness: 500, ratio: .85),
        _offset.value,
        0,
        0,
        snapToEnd: true,
      ),
    );
  }

  void _release(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final music = context.read<MusicController>();
    final prefs = music.preferences;
    final velocity = details.primaryVelocity ?? 0;
    final fling =
        velocity.sign == _travel.sign &&
        velocity.abs() * prefs.sensitivity >= 550;
    final distance = _travel * prefs.sensitivity;
    if (_horizontal) {
      if (music.queue.length > 1 &&
          prefs.swipeTracks &&
          (distance.abs() >= 56 || fling)) {
        prefs.feedback();
        unawaited(distance < 0 ? music.next() : music.previous());
      }
    } else if (distance < 0 && (distance <= -_openDistance || fling)) {
      prefs.feedback();
      widget.onExpand(math.max(0.0, -velocity));
      // Keep the surface and cover at the release point until Hero measures
      // them. The return spring then runs under the opening sheet.
      _travel = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_dragging) _settle();
      });
      return;
    } else if (prefs.swipeMinimize && distance >= 56) {
      prefs.feedback();
      unawaited(music.stop());
    }
    _settle();
  }

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final prefs = music.preferences;
    final multiple = context.select((MusicController m) => m.queue.length > 1);
    final reduced = AppAnimations.disabled(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final track = widget.track;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final compact = prefs.compactMini;
        // Keep the winning recognizer alive until it can reset its offset.
        final swipe =
            (multiple && prefs.swipeTracks) || (_dragging && _horizontal);
        final tint = prefs.dynamicColors && !highContrast;
        return Center(
          heightFactor: 1,
          child: Container(
            constraints: BoxConstraints(maxWidth: compact ? 420 : 600),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: _verticalInset,
            ),
            child: Listener(
              // Once a drag has won its arena Flutter reports a pointer
              // cancellation as a drag end, even beyond the stop threshold.
              onPointerCancel: (_) {
                if (mounted && _dragging) _settle();
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: swipe ? (_) => _start(true) : null,
                onHorizontalDragUpdate: swipe ? _move : null,
                onHorizontalDragEnd: swipe ? _release : null,
                onVerticalDragStart: (_) => _start(false),
                onVerticalDragUpdate: _move,
                onVerticalDragEnd: _release,
                child: AnimatedBuilder(
                  animation: _offset,
                  builder: (context, child) {
                    final value = reduced ? 0.0 : _offset.value;
                    final growth = _horizontal
                        ? 0.0
                        : (-value).clamp(0.0, 112.0);
                    return Transform.translate(
                      offset: _horizontal
                          ? Offset(value, 0)
                          : Offset(0, value + growth),
                      child: Opacity(
                        opacity: _horizontal
                            ? 1
                            : (1 - value / 120).clamp(.2, 1.0),
                        // Expand upward without moving the dock or page body.
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: growth > 0
                                ? _restHeight
                                : double.infinity,
                          ),
                          child: OverflowBox(
                            alignment: Alignment.bottomCenter,
                            fit: OverflowBoxFit.deferToChild,
                            minHeight: growth > 0 ? _restHeight + growth : 0,
                            maxHeight: double.infinity,
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                  child: NovaGlassSurface(
                    key: widget.surface,
                    borderRadius: BorderRadius.circular(
                      compact ? AppRadius.pill : AppRadius.xl,
                    ),
                    child: _ArtworkTint(
                      url: tint ? track.art : '',
                      fallback: tint && track.isNative
                          ? musicCoverColors(context.appColors, track)
                          : null,
                      animate: !reduced && prefs.animatedBackground,
                      child: Material(
                        type: MaterialType.transparency,
                        child: _MiniControls(
                          track: track,
                          compact: compact,
                          restHeight: () => _restHeight,
                          multiple: multiple,
                          doubleTapFavorite: prefs.doubleTapFavorite,
                          expand: () {
                            prefs.feedback();
                            widget.onExpand(0);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ArtworkTint extends StatefulWidget {
  const _ArtworkTint({
    required this.url,
    required this.fallback,
    required this.animate,
    required this.child,
  });
  final String url;
  final MusicArtworkPalette? fallback;
  final bool animate;
  final Widget child;

  @override
  State<_ArtworkTint> createState() => _ArtworkTintState();
}

class _ArtworkTintState extends State<_ArtworkTint> {
  Future<MusicArtworkPalette?>? _load() => widget.url.isEmpty
      ? null
      : ArtworkPaletteService.instance.extract(widget.url);

  late Future<MusicArtworkPalette?>? _palette = _load();

  @override
  void didUpdateWidget(_ArtworkTint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _palette = _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final strength = colors.isDark ? .28 : .15;
    return FutureBuilder<MusicArtworkPalette?>(
      future: _palette,
      builder: (context, snapshot) {
        final palette =
            (_palette == null ? null : snapshot.data) ?? widget.fallback;
        return AnimatedContainer(
          duration: widget.animate
              ? NovaMotion.duration(context, NovaMotion.complex)
              : Duration.zero,
          curve: AppAnimations.curve,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                palette?.primary.withValues(alpha: strength) ??
                    Colors.transparent,
                palette?.secondary.withValues(alpha: strength * .55) ??
                    Colors.transparent,
              ],
            ),
          ),
          child: widget.child,
        );
      },
    );
  }
}
