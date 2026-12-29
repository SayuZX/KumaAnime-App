import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/tiles/tiles.dart';

class AppRadioTile extends StatelessWidget {
  const AppRadioTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.description,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? description;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: FluentTile(
        title: label,
        description: description,
        onTap: onTap,
        trailing: AppRadioIndicator(selected: selected),
      ),
    );
  }
}

class AppRadioIndicator extends StatelessWidget {
  const AppRadioIndicator({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AnimatedContainer(
      duration: AppAnimations.disabled(context)
          ? Duration.zero
          : AppAnimations.fast,
      curve: AppAnimations.curve,
      width: AppSpacing.xl,
      height: AppSpacing.xl,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? colors.accent : Colors.transparent,
        border: Border.all(
          color: selected ? colors.accent : colors.textSub,
          width: 2,
        ),
      ),
      child: selected
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.onAccent,
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
