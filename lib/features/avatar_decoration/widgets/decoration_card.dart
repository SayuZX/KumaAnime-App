import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/animation/cosmetic_art.dart';
import '../../cosmetics/widgets/nova_cosmetic_preview.dart';
import '../models/decoration_model.dart';
import '../models/decoration_product.dart';

class DecorationCard extends StatelessWidget {
  const DecorationCard({
    super.key,
    required this.item,
    required this.status,
    required this.onPressed,
    required this.onFavorite,
    required this.imageUrl,
    required this.name,
    required this.animated,
    required this.loading,
    this.collectionLabel,
  });

  final DecorationProduct item;
  final DecorationStatus status;
  final String imageUrl, name;
  final String? collectionLabel;
  final bool animated, loading;
  final VoidCallback onPressed;
  final Future<void> Function() onFavorite;

  static double height(BuildContext context, double width, DecorationSlot slot) {
    final scale = MediaQuery.textScalerOf(context);
    final art = slot == DecorationSlot.nameplate
        ? width / CosmeticArt.nameplateAspect
        : width * .86;
    final lines = slot == DecorationSlot.effect ? 2 : 1;
    final footer = scale.scale(14) * 1.4 * lines + scale.scale(12) * 1.4 + AppSpacing.xs;
    return art + math.max(AppSpacing.touchTarget, footer) + AppSpacing.md;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final id = loc.localeName == 'id';
    final label = status.label.label(id);
    final icon = switch (status.label) {
      DecorationFilter.equipped => AppIcons.checkmarkCircle02,
      DecorationFilter.owned => AppIcons.tick02,
      DecorationFilter.free => AppIcons.gift,
      _ => AppIcons.squareLock02,
    };
    final ink = status.equipped
        ? colors.success
        : status.premium ? colors.iris : colors.textSub;
    final standalone = collectionLabel != null;
    final effectCard = !standalone && item.slot == DecorationSlot.effect;
    final horizontal = standalone && item.slot != DecorationSlot.nameplate;
    final art = RepaintBoundary(
      child: NovaCosmeticPreview(item: item, imageUrl: imageUrl, name: name),
    );
    final caption = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpacing.md,
        AppSpacing.xs,
        effectCard ? AppSpacing.md : AppSpacing.touchTarget,
        AppSpacing.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (collectionLabel case final collection?) ...[
              Text(
                collection,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: colors.typography.caption,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            Text(
              item.title,
              maxLines: standalone || item.slot == DecorationSlot.effect ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: colors.typography.bodyStrong,
            ),
            const SizedBox(height: AppSpacing.xs),
            if (loading)
              const AppLoading(size: AppIconSize.xs)
            else
              Row(
                children: [
                  AppIcon(icon, size: AppIconSize.xs, color: ink),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.caption.copyWith(color: ink),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
    return Stack(
      fit: standalone ? StackFit.passthrough : StackFit.expand,
      children: [
        AppPressable(
          semanticsLabel: [
            item.title,
            collectionLabel ?? item.copy(id),
            loading ? loc.ncCheckingEllipsis : label,
            if (!loading && status.locked && status.premium)
              DecorationFilter.locked.label(id),
          ].join(', '),
          onTap: onPressed,
          enableScale: animated,
          selected: status.equipped,
          color: colors.layer,
          selectedColor: colors.successSoft,
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderColor: colors.hairline,
          selectedBorderColor: colors.success,
          focusedBorderColor: colors.accent,
          child: ExcludeSemantics(
            child: horizontal
                ? Row(
                    children: [
                      const SizedBox(width: AppSpacing.sm),
                      SizedBox.square(dimension: AppSpacing.touchTarget * 2, child: art),
                      Expanded(child: caption),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: standalone ? MainAxisSize.min : MainAxisSize.max,
                    children: [
                      if (standalone)
                        AspectRatio(aspectRatio: CosmeticArt.nameplateAspect, child: art)
                      else
                        Expanded(child: art),
                      caption,
                    ],
                  ),
          ),
        ),
        PositionedDirectional(
          end: 0,
          top: effectCard ? 0 : null,
          bottom: effectCard ? null : AppSpacing.sm,
          child: _FavoriteButton(selected: status.favorite, onPressed: onFavorite),
        ),
      ],
    );
  }
}

class _FavoriteButton extends StatefulWidget {
  const _FavoriteButton({required this.selected, required this.onPressed});
  final bool selected;
  final Future<void> Function() onPressed;

  @override
  State<_FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends State<_FavoriteButton> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return AppIconButton(
      icon: NovaIcons.favorite,
      isSelected: widget.selected,
      tooltip: widget.selected ? loc.novaInboxUnfavorite : loc.novaInboxFavorite,
      color: widget.selected ? colors.peach : colors.textSub,
      onPressed: _saving ? null : _save,
    );
  }
}
