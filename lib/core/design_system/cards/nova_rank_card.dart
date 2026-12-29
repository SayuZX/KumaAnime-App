import 'nova_card.dart';

class NovaRankCard extends NovaCard {
  const NovaRankCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.decoration,
    super.color,
    super.seasonal,
  }) : super(variant: NovaCardVariant.rank);
}
