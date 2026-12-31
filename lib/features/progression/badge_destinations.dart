import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

class BadgeDestinations extends StatelessWidget {
  const BadgeDestinations({super.key, this.onReturn, this.collectionOnly = false});

  final VoidCallback? onReturn;
  final bool collectionOnly;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final type = context.appColors.typography;
    Widget link(String id, String label, BadgeCollectionPage page) => InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () async {
        await AndroidRoutes.push<void>(context, page);
        if (context.mounted) onReturn?.call();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: NovaBadge(id: id, size: 32)),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                fit: collectionOnly ? FlexFit.tight : FlexFit.loose,
                child: Text(label, style: type.bodyStrong),
              ),
              if (collectionOnly)
                const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
            ],
          ),
        ),
      ),
    );
    return Material(
      color: context.appColors.layer,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        children: [
          link('nova_achievements_legend', collectionOnly ? labels.title : labels.collection,
              const BadgeCollectionPage()),
          if (!collectionOnly) ...[
            link('nova_achievements_shooting_star', labels.missions,
                const BadgeCollectionPage(showMissions: true)),
            link('nova_on_the_guest_list', labels.events,
                const BadgeCollectionPage(showEvents: true)),
          ],
        ],
      ),
    );
  }
}
