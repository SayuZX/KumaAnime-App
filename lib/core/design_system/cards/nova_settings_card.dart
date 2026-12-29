import 'nova_card.dart';

class NovaSettingsCard extends NovaCard {
  const NovaSettingsCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.decoration,
    super.color,
    super.seasonal,
  }) : super(variant: NovaCardVariant.settings);
}
