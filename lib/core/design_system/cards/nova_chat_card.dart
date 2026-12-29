import 'nova_card.dart';

class NovaChatCard extends NovaCard {
  const NovaChatCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.decoration,
    super.color,
    super.seasonal,
  }) : super(variant: NovaCardVariant.chat);
}
