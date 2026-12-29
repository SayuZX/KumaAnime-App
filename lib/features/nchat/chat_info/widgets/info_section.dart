import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaSettingsCard;
import 'package:material_ui/material_ui.dart';

class NChatInfoSection extends StatelessWidget {
  const NChatInfoSection({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => NovaSettingsCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  );
}
