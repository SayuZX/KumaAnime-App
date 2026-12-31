import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class InboxSurface extends StatelessWidget {
  const InboxSurface({
    super.key,
    required this.child,
    required this.onRefresh,
    required this.cancelSelection,
  });
  final Widget child;
  final Future<void> Function() onRefresh;
  final VoidCallback? cancelSelection;

  @override
  Widget build(BuildContext context) {
    final reduce =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context) ||
        NChatPerformance.watch(context) == NChatTier.lite;
    final duration = reduce ? Duration.zero : NChatTokens.normal;
    final accent = NChatLook.of(context).accent;
    final active = TickerMode.valuesOf(context).enabled;
    return PopScope(
      canPop: cancelSelection == null || !active,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && active) cancelSelection?.call();
      },
      child: TweenAnimationBuilder<double>(
        duration: duration,
        tween: Tween(begin: reduce ? 1 : 0, end: 1),
        curve: AppAnimations.enter,
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, AppSpacing.sm * (1 - t)),
            child: child,
          ),
        ),
        child: RefreshIndicator(
          onRefresh: onRefresh,
          color: accent,
          child: child,
        ),
      ),
    );
  }
}
