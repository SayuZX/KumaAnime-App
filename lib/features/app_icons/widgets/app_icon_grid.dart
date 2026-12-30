import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/app_icon_model.dart';
import 'app_icon_card.dart';

class AppIconGrid extends StatelessWidget {
  const AppIconGrid({
    super.key,
    required this.icons,
    required this.currentId,
    required this.previewId,
    required this.premium,
    required this.onPreview,
  });

  final List<AppIconModel> icons;
  final String currentId, previewId;
  final bool premium;
  final ValueChanged<AppIconModel>? onPreview;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = AppSpacing.sm;
        final width = box.maxWidth;
        final minWidth = math.max(84.0, scaler.scale(12) * 5 + AppSpacing.lg);
        final capacity = NovaResponsive.gridColumns(
          width + gap,
          minTileWidth: minWidth + gap,
          minColumns: 1,
          maxColumns: width >= NovaResponsive.mediumWidth ? 6 : 3,
        );
        final rows = (icons.length / capacity).ceil();
        final columns = (icons.length / rows).ceil();
        final tile = ((width + gap) / columns).floorToDouble() - gap;
        final size = math.min(80.0, tile * .64);
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final icon in icons)
              SizedBox(
                width: tile,
                child: AppIconCard(
                  key: ValueKey('app-icon-${icon.id}'),
                  icon: icon,
                  size: size,
                  applied: currentId == icon.id,
                  selected: previewId == icon.id,
                  locked: icon.requiresPremium && !premium,
                  onTap: onPreview == null ? null : () => onPreview!(icon),
                ),
              ),
          ],
        );
      },
    );
  }
}
