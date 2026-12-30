import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_icon_model.dart';

class AppIconArtwork extends StatelessWidget {
  const AppIconArtwork({super.key, required this.icon, required this.size});

  final AppIconModel icon;
  final double size;

  static BorderRadius corners(double size) => BorderRadius.circular(size * .24);

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: corners(size),
    child: Image.asset(
      icon.asset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    ),
  );
}

class AppIconCard extends StatelessWidget {
  const AppIconCard({
    super.key,
    required this.icon,
    required this.size,
    required this.applied,
    required this.selected,
    required this.locked,
    required this.onTap,
  });

  final AppIconModel icon;
  final double size;
  final bool applied, selected, locked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l = AppLocalizations.of(context);
    final name = icon.isDefault ? l.appIconDefault : icon.name;
    return Semantics(
      button: true,
      onTap: onTap,
      enabled: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: [
        name,
        icon.theme,
        if (applied) l.appIconApplied,
        if (locked) l.appIconLocked,
      ].join(', '),
      child: AppPressable(
        onTap: onTap,
        enabled: onTap != null,
        selected: selected,
        transparentSurface: true,
        selectedColor: colors.accentSoft,
        selectedBorderColor: colors.accentBorder,
        focusedBorderColor: colors.accent,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        excludeFromSemantics: true,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: ExcludeSemantics(
          child: Column(
            spacing: AppSpacing.xs,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: AppIconArtwork.corners(
                        size + AppSpacing.sm,
                      ),
                      border: applied
                          ? Border.all(color: colors.accent, width: 2)
                          : null,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      child: AppIconArtwork(icon: icon, size: size),
                    ),
                  ),
                  if (applied)
                    PositionedDirectional(
                      end: -AppSpacing.xs,
                      bottom: -AppSpacing.xs,
                      child: Container(
                        width: AppIconSize.action,
                        height: AppIconSize.action,
                        decoration: BoxDecoration(
                          color: colors.accent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.background,
                            width: 2,
                          ),
                        ),
                        child: AppIcon(
                          AppIcons.tick02,
                          size: AppIconSize.sm,
                          color: colors.onAccent,
                        ),
                      ),
                    ),
                ],
              ),
              Text(
                name,
                textAlign: TextAlign.center,
                style: colors.typography.bodyStrong.copyWith(
                  color: selected ? colors.accent : colors.text,
                ),
              ),
              if (locked) const _PremiumBadge(),
            ],
          ),
        ),
      ),
    );
  }
}

class _PremiumBadge extends StatelessWidget {
  const _PremiumBadge();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.warningSoft,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.itemTight,
          vertical: AppSpacing.xs / 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.xs,
          children: [
            AppIcon(
              AppIcons.lock,
              size: AppIconSize.tiny,
              color: colors.warning,
            ),
            Flexible(
              child: Text(
                AppLocalizations.of(context).ahPremium,
                style: colors.typography.caption.copyWith(
                  color: colors.warning,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
