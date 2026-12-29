import 'nova_card.dart';

class NovaMediaCard extends NovaCard {
  const NovaMediaCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.decoration,
    super.color,
    super.seasonal,
  }) : super(variant: NovaCardVariant.media);
}
