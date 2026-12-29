import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart'
    show roomMotion;
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

/// Keep the active target fixed while a previous action fades out. In particular,
/// a disappearing send control must never receive a second tap or keyboard focus.
class NChatComposerAction extends StatelessWidget {
  const NChatComposerAction({super.key, required this.child, this.count = 0});

  final Widget child;
  final int count;

  @override
  Widget build(BuildContext context) {
    final duration = roomMotion(context);
    final button = duration == Duration.zero
        ? child
        : AnimatedSwitcher(
            duration: duration,
            reverseDuration: NChatTokens.fast,
            switchInCurve: AppAnimations.curve,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: animation.drive(
                  Tween<double>(
                    begin: AppSpacing.buttonCompact / AppSpacing.touchTarget,
                    end: 1,
                  ),
                ),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.center,
              children: [
                for (final old in previous)
                  ExcludeFocus(
                    child: ExcludeSemantics(child: IgnorePointer(child: old)),
                  ),
                if (current != null) current,
              ],
            ),
            child: child,
          );
    return SizedBox.square(
      dimension: AppSpacing.touchTarget,
      child: count > 1
          ? Badge.count(
              count: count,
              backgroundColor: context.appColors.sheet,
              textColor: context.appColors.accent,
              child: button,
            )
          : button,
    );
  }
}
