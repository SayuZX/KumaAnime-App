import 'nova_card.dart';

class NovaEventCard extends NovaCard {
  const NovaEventCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.decoration,
    super.color,
    super.seasonal,
  }) : super(variant: NovaCardVariant.event);
}
