import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/animations/app_pressable.dart';
import 'package:kumaanime/core/ui/cards/catalog_grid.dart';
import 'package:kumaanime/core/theme/nova_palette.dart';
import 'package:kumaanime/core/design_system/decorations/event_ornament.dart';

class AppContentCard extends StatelessWidget {
  final String title;
  final Widget artwork;
  final String? rating;
  final String? badge;
  final String? metadata;
  final Object? metaIcon;
  final double? progress;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool reserveMetadata;
  final bool seasonal;

  const AppContentCard({
    super.key,
    required this.title,
    required this.artwork,
    required this.onTap,
    this.onLongPress,
    this.rating,
    this.badge,
    this.metadata,
    this.metaIcon,
    this.progress,
    this.reserveMetadata = true,
    this.seasonal = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final hasMeta = metadata?.isNotEmpty == true;
    final radius = BorderRadius.circular(AppRadius.md);
    return LayoutBuilder(
      builder: (context, box) {
        final caption = posterCaptionHeight(
          context,
          metadata: reserveMetadata || hasMeta,
        );
        final available = box.hasBoundedHeight
            ? (box.maxHeight - caption).clamp(0.0, box.maxHeight)
            : box.maxWidth * 1.5;
        final posterHeight =
            !hasMeta && !reserveMetadata && available > box.maxWidth * 1.5
            ? box.maxWidth * 1.5
            : available;
        return AppPressable(
          onTap: onTap,
          onLongPress: onLongPress,
          transparentSurface: true,
          clipBehavior: Clip.none,
          borderRadius: radius,
          pressedScale: .978,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: posterHeight,
                child: ClipRRect(
                  borderRadius: radius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ExcludeSemantics(child: artwork),
                      if (seasonal &&
                          box.maxWidth >= 100 &&
                          posterHeight >= 100 &&
                          (rating == null ||
                              box.maxWidth >=
                                  48 +
                                      MediaQuery.textScalerOf(context)
                                          .scale(56)))
                        const PositionedDirectional(
                          top: AppSpacing.sm,
                          end: AppSpacing.sm,
                          child: NovaEventOrnament(),
                        ),
                      if (rating?.isNotEmpty == true && box.maxWidth >= 56)
                        PositionedDirectional(
                          top: 8,
                          start: 8,
                          end: 8,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _PosterLabel(label: rating!, rating: true),
                          ),
                        ),
                      if (badge?.isNotEmpty == true && box.maxWidth >= 56)
                        PositionedDirectional(
                          bottom: 8,
                          start: 8,
                          end: 8,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _PosterLabel(label: badge!),
                          ),
                        ),
                      if (progress != null && progress! > 0)
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: LinearProgressIndicator(
                            value: progress,
                            color: palette.accent,
                            backgroundColor: Colors.black54,
                            minHeight: 4,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyStrongBase.copyWith(
                    color: palette.text,
                    fontSize: 14,
                    height: 1.25,
                  ),
                ),
              ),
              if (hasMeta) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (metaIcon != null) ...[
                      AppIcon(
                        metaIcon!,
                        size: AppIconSize.xs,
                        color: palette.textSub,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        metadata!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.captionBase.copyWith(
                          color: palette.textSub,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PosterLabel extends StatelessWidget {
  final String label;
  final bool rating;
  const _PosterLabel({required this.label, this.rating = false});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: NovaPalette.mediaScrim,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rating) ...[
              const AppIcon(
                Icons.star_rounded,
                size: AppIconSize.xs,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: palette.typography.caption.copyWith(
                  fontSize: 11.5,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
