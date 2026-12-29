import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/animations/app_bounce.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Resolves opaque interactive surface colors across idle, selected, hovered,
/// focused, pressed, and disabled states so cards and buttons never turn
/// translucent over wallpapers or lists.
class AppSurfaceStateColors {
  const AppSurfaceStateColors._();

  static Color resolve({
    required Color base,
    required bool enabled,
    required bool selected,
    required bool pressed,
    required bool focused,
    required bool hovered,
    Color? selectedColor,
    Color? pressedColor,
    Color? focusedColor,
    Color? disabledColor,
    Color? accentColor,
    AppColors? colors,
  }) {
    final palette = colors ?? appTheme;
    final isTransparentBase = base.a == 0.0;
    if (!isTransparentBase && base.a < 1) base = palette.surface(color: base);
    final accent = accentColor ?? palette.accent;
    final ink = palette.isDark ? Colors.white : Colors.black;

    if (!enabled) {
      if (disabledColor != null) return palette.surface(color: disabledColor);
      if (isTransparentBase) return Colors.transparent;
      // Blend toward background while keeping the surface fully opaque.
      return Color.alphaBlend(palette.background.withValues(alpha: 0.36), base);
    }

    Color surface = base;
    if (selected) {
      if (selectedColor != null) {
        surface = palette.surface(color: selectedColor);
      } else if (isTransparentBase) {
        surface = Color.alphaBlend(
          accent.withValues(alpha: palette.isDark ? 0.22 : 0.14),
          palette.layer,
        );
      } else {
        surface = Color.alphaBlend(
          accent.withValues(alpha: palette.isDark ? 0.20 : 0.14),
          surface,
        );
      }
    }

    if (pressed) {
      if (pressedColor != null) return palette.surface(color: pressedColor);
      if (isTransparentBase && !selected) {
        return Color.alphaBlend(
          ink.withValues(alpha: palette.isDark ? 0.08 : 0.06),
          palette.layer,
        );
      }
      return Color.alphaBlend(
        ink.withValues(alpha: palette.isDark ? 0.09 : 0.07),
        surface,
      );
    }

    if (focused) {
      if (focusedColor != null) return palette.surface(color: focusedColor);
      if (isTransparentBase && !selected) {
        return Color.alphaBlend(
          accent.withValues(alpha: palette.isDark ? 0.12 : 0.08),
          palette.layer,
        );
      }
      return Color.alphaBlend(
        accent.withValues(alpha: palette.isDark ? 0.10 : 0.07),
        surface,
      );
    }

    if (hovered) {
      if (isTransparentBase && !selected) {
        return ink.withValues(alpha: palette.isDark ? 0.05 : 0.04);
      }
      return Color.alphaBlend(
        ink.withValues(alpha: palette.isDark ? 0.05 : 0.04),
        surface,
      );
    }

    return surface;
  }
}

/// Reusable pressable surface with subtle spring scale, preserved opaque
/// surface colors across all interaction states, clean ripple clipping,
/// and unified gesture handling without scroll/tap arena conflicts.
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onLongPressStart,
    this.onDoubleTap,
    this.onSecondaryTapUp,
    this.enabled = true,
    this.selected = false,
    this.enableScale = true,
    this.pressedScale = AppBounce.defaultPressedScale,
    this.color,
    this.selectedColor,
    this.pressedColor,
    this.focusedColor,
    this.disabledColor,
    this.splashColor,
    this.highlightColor,
    this.borderColor,
    this.selectedBorderColor,
    this.focusedBorderColor,
    this.borderWidth = 1.0,
    this.borderRadius,
    this.shape,
    this.elevation = 0,
    this.pressedElevation,
    this.shadows,
    this.padding,
    this.margin,
    this.constraints,
    this.clipBehavior = Clip.antiAlias,
    this.semanticsLabel,
    this.excludeFromSemantics = false,
    this.focusNode,
    this.autofocus = false,
    this.transparentSurface = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureLongPressStartCallback? onLongPressStart;
  final VoidCallback? onDoubleTap;
  final GestureTapUpCallback? onSecondaryTapUp;

  final bool enabled;
  final bool selected;
  final bool enableScale;
  final double pressedScale;

  /// Base surface fill. Defaults to [AppColors.layer] unless
  /// [transparentSurface] is true.
  final Color? color;
  final Color? selectedColor;
  final Color? pressedColor;
  final Color? focusedColor;
  final Color? disabledColor;
  final Color? splashColor;
  final Color? highlightColor;

  final Color? borderColor;
  final Color? selectedBorderColor;
  final Color? focusedBorderColor;
  final double borderWidth;

  final BorderRadius? borderRadius;
  final ShapeBorder? shape;
  final double elevation;
  final double? pressedElevation;
  final List<BoxShadow>? shadows;

  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BoxConstraints? constraints;
  final Clip clipBehavior;

  final String? semanticsLabel;
  final bool excludeFromSemantics;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Explicitly allow a transparent resting fill (e.g. ghost/text buttons).
  final bool transparentSurface;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  final ValueNotifier<_InteractionState> _state = ValueNotifier(
    const _InteractionState(),
  );

  bool get _hasAction =>
      widget.onTap != null ||
      widget.onLongPress != null ||
      widget.onLongPressStart != null ||
      widget.onDoubleTap != null ||
      widget.onSecondaryTapUp != null;

  bool get _interactive => widget.enabled && _hasAction;

  void _update({bool? pressed, bool? focused, bool? hovered}) {
    final prev = _state.value;
    final next = _InteractionState(
      pressed: pressed ?? prev.pressed,
      focused: focused ?? prev.focused,
      hovered: hovered ?? prev.hovered,
    );
    if (next != prev) _state.value = next;
  }

  @override
  void didUpdateWidget(covariant AppPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_interactive && _state.value.pressed) {
      _update(pressed: false);
    }
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  ShapeBorder? _resolvedShape(BorderRadius radius, Color? borderColor) {
    final side = (borderColor != null && borderColor.a > 0)
        ? BorderSide(color: borderColor, width: widget.borderWidth)
        : BorderSide.none;
    if (widget.shape != null) {
      if (widget.shape is OutlinedBorder && side != BorderSide.none) {
        return (widget.shape! as OutlinedBorder).copyWith(side: side);
      }
      return widget.shape;
    }
    return RoundedRectangleBorder(borderRadius: radius, side: side);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final radius = widget.borderRadius ?? BorderRadius.circular(AppRadius.md);
    final baseColor =
        widget.color ??
        (widget.transparentSurface ? Colors.transparent : palette.layer);
    final reduce =
        AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : AppAnimations.fast;

    final staticInner = widget.padding != null || widget.constraints != null
        ? Container(
            constraints: widget.constraints,
            padding: widget.padding,
            child: widget.child,
          )
        : widget.child;

    Widget content = ValueListenableBuilder<_InteractionState>(
      valueListenable: _state,
      child: staticInner,
      builder: (context, st, cachedChild) {
        final effectivePressed = _interactive && st.pressed;
        final surfaceColor = AppSurfaceStateColors.resolve(
          base: baseColor,
          colors: palette,
          enabled: widget.enabled,
          selected: widget.selected,
          pressed: effectivePressed,
          focused: _interactive && st.focused,
          hovered: _interactive && st.hovered,
          selectedColor: widget.selectedColor,
          pressedColor: widget.pressedColor,
          focusedColor: widget.focusedColor,
          disabledColor: widget.disabledColor,
        );

        final borderCol = st.focused && _interactive
            ? (widget.focusedBorderColor ?? palette.accentBorder)
            : widget.selected
            ? (widget.selectedBorderColor ?? widget.borderColor)
            : widget.borderColor;

        final resolvedShape = _resolvedShape(radius, borderCol);
        final effectiveElevation = effectivePressed
            ? (widget.pressedElevation ?? (widget.elevation * 0.5))
            : widget.elevation;

        final splash =
            widget.splashColor ??
            palette.accent.withValues(alpha: palette.isDark ? 0.14 : 0.10);
        final highlight =
            widget.highlightColor ??
            palette.accent.withValues(alpha: palette.isDark ? 0.08 : 0.05);

        final materialType = surfaceColor.a == 0.0
            ? MaterialType.transparency
            : MaterialType.canvas;

        Widget inkBody = InkWell(
          onTap: _interactive ? widget.onTap : null,
          onDoubleTap: _interactive ? widget.onDoubleTap : null,
          onLongPress: (_interactive && widget.onLongPressStart == null)
              ? widget.onLongPress
              : null,
          onSecondaryTapUp: _interactive ? widget.onSecondaryTapUp : null,
          onHighlightChanged: _interactive ? (v) => _update(pressed: v) : null,
          onFocusChange: _interactive ? (v) => _update(focused: v) : null,
          onHover: _interactive ? (v) => _update(hovered: v) : null,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          canRequestFocus: _interactive,
          customBorder: widget.shape,
          borderRadius: widget.shape == null ? radius : null,
          splashColor: splash,
          highlightColor: highlight,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: cachedChild,
        );

        if (_interactive && widget.onLongPressStart != null) {
          inkBody = GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPressStart: (details) {
              _update(pressed: false);
              widget.onLongPressStart!(details);
            },
            child: inkBody,
          );
        }

        Widget surface = Material(
          type: materialType,
          color: materialType == MaterialType.transparency
              ? null
              : surfaceColor,
          elevation: effectiveElevation,
          shadowColor: Colors.black.withValues(alpha: 0.24),
          surfaceTintColor: Colors.transparent,
          shape: resolvedShape,
          clipBehavior: widget.clipBehavior,
          animationDuration: duration,
          child: inkBody,
        );

        if (widget.shadows != null && widget.shadows!.isNotEmpty) {
          surface = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: widget.shape == null ? radius : null,
              boxShadow: widget.shadows,
            ),
            child: surface,
          );
        }

        return AppBounce(
          pressed: effectivePressed,
          pressedScale: widget.pressedScale,
          enabled: _interactive && widget.enableScale,
          repaintBoundary: false,
          child: surface,
        );
      },
    );

    if (widget.margin != null) {
      content = Padding(padding: widget.margin!, child: content);
    }

    if (widget.excludeFromSemantics) return content;

    return Semantics(
      button: _hasAction,
      enabled: widget.enabled,
      selected: widget.selected ? true : null,
      label: widget.semanticsLabel,
      child: content,
    );
  }
}

@immutable
class _InteractionState {
  const _InteractionState({
    this.pressed = false,
    this.focused = false,
    this.hovered = false,
  });

  final bool pressed;
  final bool focused;
  final bool hovered;

  @override
  bool operator ==(Object other) =>
      other is _InteractionState &&
      other.pressed == pressed &&
      other.focused == focused &&
      other.hovered == hovered;

  @override
  int get hashCode => Object.hash(pressed, focused, hovered);
}
