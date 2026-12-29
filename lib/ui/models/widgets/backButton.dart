import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

class KumaBackButton extends StatelessWidget {
  final Color? color;
  final double size;
  final VoidCallback? onTap;

  const KumaBackButton({
    super.key,
    this.color,
    this.size = AppIconSize.md,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      onPressed: onTap ?? () => Navigator.of(context).maybePop(),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      icon: Directionality.of(context) == TextDirection.rtl
          ? AppIcons.arrowRight01
          : AppIcons.arrowLeft01,
      color: color,
      iconSize: size,
    );
  }
}
