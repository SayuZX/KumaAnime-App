import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/animations/animations.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Cinematic dark obsidian button surface used across Nova's video player
/// controls. Preserves rich, legible fill across idle, pressed, focused,
/// selected, and disabled states with subtle spring press scale.
class NovaGlassButton extends StatelessWidget {
  const NovaGlassButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 44,
    this.iconSize = 22,
    this.selected = false,
    this.prominent = false,
    this.iconColor,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final bool selected;
  final bool prominent;
  final Color? iconColor;

  static const Color _obsidianFill = Color(0xCC12161E);
  static const Color _obsidianPressed = Color(0xE6222834);
  static const Color _obsidianDisabled = Color(0x8812161E);

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final accent = AppTokens.accent;
    final baseFill = prominent
        ? accent
        : (selected
            ? Color.alphaBlend(accent.withValues(alpha: 0.28), _obsidianFill)
            : _obsidianFill);
    final fg = iconColor ??
        (prominent
            ? AppTokens.onAccent
            : (selected ? accent : Colors.white));

    return Tooltip(
      message: tooltip,
      child: AppPressable(
        onTap: onPressed,
        enabled: enabled,
        selected: selected,
        semanticsLabel: tooltip,
        pressedScale: prominent ? 0.93 : 0.94,
        color: baseFill,
        selectedColor: baseFill,
        pressedColor: prominent
            ? Color.alphaBlend(Colors.black.withValues(alpha: 0.16), accent)
            : _obsidianPressed,
        disabledColor: _obsidianDisabled,
        borderColor: prominent
            ? Colors.transparent
            : Colors.white.withValues(alpha: selected ? 0.34 : 0.14),
        selectedBorderColor: accent.withValues(alpha: 0.7),
        shape: const CircleBorder(),
        constraints: BoxConstraints.tightFor(width: size, height: size),
        splashColor: (prominent ? AppTokens.onAccent : Colors.white)
            .withValues(alpha: 0.16),
        highlightColor: Colors.white.withValues(alpha: 0.08),
        child: Center(
          child: Icon(
            icon,
            size: iconSize,
            color: enabled ? fg : fg.withValues(alpha: 0.42),
          ),
        ),
      ),
    );
  }
}

/// Compact cinematic glass pill for speed, quality, server, subtitle, and
/// skip actions in the Nova player overlay.
class NovaGlassPill extends StatelessWidget {
  const NovaGlassPill({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.selected = false,
    this.accentFill = false,
    this.semanticsLabel,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected;
  final bool accentFill;
  final String? semanticsLabel;

  static const Color _pillBase = Color(0xCC12161E);
  static const Color _pillPressed = Color(0xE6222834);

  @override
  Widget build(BuildContext context) {
    final accent = AppTokens.accent;
    final fill = accentFill
        ? accent
        : (selected
            ? Color.alphaBlend(accent.withValues(alpha: 0.28), _pillBase)
            : _pillBase);
    final fg = accentFill
        ? AppTokens.onAccent
        : (selected ? accent : Colors.white);

    return AppPressable(
      onTap: onTap,
      enabled: onTap != null,
      selected: selected,
      semanticsLabel: semanticsLabel ?? label,
      pressedScale: 0.95,
      color: fill,
      selectedColor: fill,
      pressedColor: accentFill
          ? Color.alphaBlend(Colors.black.withValues(alpha: 0.16), accent)
          : _pillPressed,
      borderColor: accentFill
          ? Colors.transparent
          : Colors.white.withValues(alpha: selected ? 0.45 : 0.16),
      selectedBorderColor: accent.withValues(alpha: 0.75),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      constraints: const BoxConstraints(minHeight: 34),
      splashColor: Colors.white.withValues(alpha: 0.14),
      highlightColor: Colors.white.withValues(alpha: 0.06),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          )),
        ],
      ),
    );
  }
}
