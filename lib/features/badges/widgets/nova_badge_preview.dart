import 'package:material_ui/material_ui.dart';

import '../animations/badge_reveal.dart';
import 'nova_badge.dart';

class NovaBadgePreview extends StatelessWidget {
  const NovaBadgePreview({super.key, required this.id, this.size = 96});

  final String id;
  final double size;

  @override
  Widget build(BuildContext context) => NovaBadge(
    id: id,
    size: size,
    motion: BadgeMotion.preview,
  );
}
