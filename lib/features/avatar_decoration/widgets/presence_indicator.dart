import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_layer.dart';
import 'package:material_ui/material_ui.dart';

class PresenceIndicator extends StatelessWidget {
  const PresenceIndicator({
    super.key,
    required this.size,
    required this.isOnline,
  });

  final double size;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final id = Localizations.localeOf(context).languageCode == 'id';
    final diameter = size * .24;
    final outline = (size * .045).clamp(1.0, 3.0);
    return Positioned(
      right: size * .06,
      bottom: size * .07,
      child: IgnorePointer(
        child: NovaProfileEffectLayer.protect(
          context,
          Semantics(
            label: isOnline
                ? (id ? 'Daring' : 'Online')
                : (id ? 'Luring' : 'Offline'),
            child: Container(
              width: diameter,
              height: diameter,
              padding: EdgeInsets.all(diameter * .30),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOnline ? palette.success : palette.textSub,
                boxShadow: [
                  BoxShadow(color: palette.layer, spreadRadius: outline),
                ],
              ),
              child: isOnline
                  ? null
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.layer,
                      ),
                    ),
            ),
          ),
          outset: outline,
        ),
      ),
    );
  }
}
