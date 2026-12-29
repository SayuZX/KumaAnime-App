import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class AndroidNavItem {
  final Object icon;
  final Object? selectedIcon;
  final String label;
  final int badge;

  const AndroidNavItem({
    required this.icon,
    this.selectedIcon,
    required this.label,
    this.badge = 0,
  });

  NovaGlassNavItem toGlassItem({String? compactLabel}) => NovaGlassNavItem(
    compactLabel: compactLabel,
    icon: icon,
    selectedIcon: selectedIcon,
    label: label,
    badge: badge,
  );
}

class AndroidNavBar extends StatelessWidget {
  final List<AndroidNavItem> items;
  final int index;
  final ValueChanged<int> onSelect;

  const AndroidNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onSelect,
  });

  static const double height = AppSpacing.navBarHeight;

  @override
  Widget build(BuildContext context) {
    final loc = Localizations.of<AppLocalizations>(context, AppLocalizations);
    return NovaGlassNavigationBar(
      items: [
        for (final item in items)
          item.toGlassItem(
            compactLabel: item.label == loc?.navLibrary
                ? loc?.navLibraryCompact
                : null,
          ),
      ],
      index: index,
      onSelect: onSelect,
      height: height,
    );
  }
}
