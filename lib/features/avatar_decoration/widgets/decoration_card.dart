import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/decoration_product.dart';
import '../models/decoration_model.dart';
import '../../cosmetics/widgets/nova_cosmetic_preview.dart';

class DecorationCard extends StatelessWidget {
  const DecorationCard({
    super.key,
    required this.item,
    required this.status,
    required this.onPressed,
    required this.imageUrl,
    required this.name,
    required this.animated,
    required this.loading,
  });

  final DecorationProduct item;
  final DecorationStatus status;
  final String imageUrl, name;
  final bool animated, loading;
  final VoidCallback onPressed;

  static double height(BuildContext context, double width) {
    final scale = MediaQuery.textScalerOf(context);
    return width * .94 + 44 + scale.scale(14) * 1.30 + scale.scale(12) * 4.0;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final id = Localizations.localeOf(context).languageCode == 'id';
    final label = status.label.label(id);
    final ink = status.equipped
        ? colors.success
        : status.premium
        ? colors.iris
        : colors.text;
    final icon = switch (status.label) {
      DecorationFilter.equipped => AppIcons.checkmarkCircle02,
      DecorationFilter.owned => AppIcons.tick02,
      DecorationFilter.free => AppIcons.gift,
      DecorationFilter.premium => AppIcons.diamond01,
      _ => AppIcons.lock,
    };
    return AppPressable(
      semanticsLabel: [
        item.title,
        item.copy(id),
        if (!loading) label,
        if (status.locked && status.premium) DecorationFilter.locked.label(id),
        if (status.favorite) id ? 'Favorit' : 'Favorite',
      ].join(', '),
      onTap: onPressed,
      enableScale: animated,
      selected: status.equipped,
      color: colors.layer,
      selectedColor: colors.layer,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      selectedBorderColor: colors.success,
      focusedBorderColor: colors.accent,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: item.slot == DecorationSlot.nameplate
                  ? 352 / 66
                  : 1 / .94,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NovaCosmeticPreview(
                    item: item,
                    imageUrl: imageUrl,
                    name: name,
                    animated: false,
                  ),
                  if (status.favorite)
                    Positioned(
                      top: 7,
                      left: 7,
                      child: AppIcon(
                        NovaIcons.favorite,
                        size: 15,
                        active: true,
                        color: colors.peach,
                      ),
                    ),
                  if (!loading && status.locked && status.premium)
                    Positioned(
                      top: 7,
                      right: 7,
                      child: AppIcon(
                        AppIcons.squareLock02,
                        size: 14,
                        color: colors.textSub,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.bodyStrong.copyWith(
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.summary(id),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: colors.typography.caption.copyWith(
                        height: 1.32,
                        color: Color.lerp(colors.textSub, colors.text, .4),
                      ),
                    ),
                    const Spacer(),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: status.equipped
                            ? colors.successSoft
                            : colors.sheet,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 7,
                        ),
                        child: loading
                            ? const Center(child: AppLoading(size: 15))
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AppIcon(icon, size: 14, color: ink),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.caption.copyWith(
                                        color: ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
