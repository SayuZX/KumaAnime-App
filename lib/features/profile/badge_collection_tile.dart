import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:material_ui/material_ui.dart';

class BadgeCollectionTile extends StatelessWidget {
  const BadgeCollectionTile({super.key});

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    return FluentNavTile(
      icon: AppIcons.award01,
      title: labels.title,
      description: labels.collectionHint,
      onTap: () {
        FocusScope.of(context).unfocus();
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const BadgeCollectionPage()),
        );
      },
    );
  }
}
