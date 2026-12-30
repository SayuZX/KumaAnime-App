import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Only the simulated surface changes brightness, never global theme settings.
class PreviewPalette extends StatelessWidget {
  const PreviewPalette({super.key, required this.dark, required this.child});

  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final current = context.appColors;
    final theme = current.isDark == dark
        ? Theme.of(context)
        : AppTheme.build(dark ? AppColors.dark : AppColors.light);
    return Theme(
      data: theme,
      child: Material(color: theme.scaffoldBackgroundColor, child: child),
    );
  }
}

class PreviewControls extends StatelessWidget {
  const PreviewControls({
    super.key,
    required this.before,
    required this.onCompare,
    required this.dark,
    required this.onBrightness,
    required this.onReplay,
    required this.fullscreen,
    required this.onFullscreen,
  });

  final bool before, dark, fullscreen;
  final ValueChanged<bool> onCompare;
  final VoidCallback onBrightness, onFullscreen;
  final VoidCallback? onReplay;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final compare = FluentSegmented<bool>(
      values: const [true, false],
      selected: before,
      labelOf: (value) => value ? loc.previewBefore : loc.previewAfter,
      onChanged: onCompare,
      margin: EdgeInsets.zero,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onReplay != null)
          AppIconButton(
            icon: AppIcons.videoReplay,
            tooltip: loc.epReplayPreview,
            onPressed: onReplay,
          ),
        AppIconButton(
          icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          tooltip: dark ? loc.previewLight : loc.previewDark,
          onPressed: onBrightness,
        ),
        AppIconButton(
          icon: fullscreen
              ? Icons.fullscreen_exit_rounded
              : Icons.fullscreen_rounded,
          tooltip: fullscreen ? loc.closeFullscreen : loc.previewFullscreen,
          onPressed: onFullscreen,
        ),
      ],
    );
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(14);
              if (box.maxWidth < 10 * scale + 3 * AppSpacing.touchTarget) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [compare, actions],
                );
              }
              return Row(
                children: [
                  Expanded(child: compare),
                  actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
