import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

class ContextMenu extends StatelessWidget {
  const ContextMenu({super.key, required this.child, required this.menuItems});

  final Widget child;
  final List<FluentMenuEntry> menuItems;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onSecondaryTapUp: (details) => FluentContextMenu.show(
      context,
      position: details.globalPosition,
      entries: menuItems,
    ),
    child: child,
  );
}
