import 'nova_card.dart';

class NovaProfileCard extends NovaCard {
  const NovaProfileCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.color,
  }) : super(variant: NovaCardVariant.profile);
}
