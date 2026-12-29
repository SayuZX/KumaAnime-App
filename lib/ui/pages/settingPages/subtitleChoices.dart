import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleFontResolver.dart';

class SubtitleFonts extends StatelessWidget {
  const SubtitleFonts({super.key, required this.fonts, required this.selected,
    required this.onSelected});

  final List<String> fonts;
  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
      for (final font in fonts)
        AppAnimatedCard(
          selected: (selected ?? 'Rubik') == font,
          radius: AppRadius.md,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 14),
          onTap: () => onSelected(font),
          child: Text(font, style: context.appColors.typography.bodyStrong.copyWith(
              fontFamily: SubtitleFontResolver.resolve(font))),
        ),
    ]);
  }
}

class SubtitleColors extends StatelessWidget {
  const SubtitleColors({super.key, required this.colors, required this.selected,
    required this.onSelected});

  final List<Color> colors;
  final Color selected;
  final ValueChanged<Color> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
      for (final color in colors) _choice(color),
    ]);
  }

  Widget _choice(Color color) {
    final active = color == selected || (color.a == 0 && selected.a == 0);
    return Semantics(
      selected: active,
      child: IconButton(
        onPressed: () => onSelected(color),
        tooltip: '#${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}',
        icon: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle,
              border: Border.all(color: active ? AppTokens.text : AppTokens.strokeStrong)),
          child: active
              ? AppIcon(AppIcons.tick02, size: AppIconSize.md,
                  color: color.a == 0 ? AppTokens.text :
                      color.computeLuminance() > 0.179 ? Colors.black : Colors.white)
              : color.a == 0 ? AppIcon(AppIcons.cancel01,
                  size: AppIconSize.sm, color: AppTokens.textSub) : null,
        ),
      ),
    );
  }
}
