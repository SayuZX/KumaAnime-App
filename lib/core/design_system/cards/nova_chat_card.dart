import 'nova_card.dart';

class NovaChatCard extends NovaCard {
  const NovaChatCard({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.padding,
    super.margin,
    super.color,
  }) : super(variant: NovaCardVariant.chat);
}
