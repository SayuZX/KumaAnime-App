import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:material_ui/material_ui.dart';

class NChatTypingIndicator extends StatefulWidget {
  const NChatTypingIndicator({super.key, required this.label});
  final String label;
  @override
  State<NChatTypingIndicator> createState() => _TypingState();
}

class _TypingState extends State<NChatTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (roomMotion(context) == Duration.zero ||
        !TickerMode.valuesOf(context).enabled) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = NChatLook.of(context).accent;
    return Row(
      children: [
        if (_clock.isAnimating)
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, child) => Row(
                children: [
                  for (var n = 0; n < 3; n++)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: AppSpacing.xs,
                      ),
                      child: Transform.translate(
                        offset: Offset(
                          0,
                          -2 * math.sin(2 * math.pi * (_clock.value - n / 5)),
                        ),
                        child: child,
                      ),
                    ),
                ],
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: tint),
                child: const SizedBox.square(dimension: AppSpacing.xs),
              ),
            ),
          ),
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.appColors.typography.caption.copyWith(
              color: tint,
              height: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
