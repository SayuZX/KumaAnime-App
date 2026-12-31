import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

/// The system IME already interpolates its insets. Only the custom panel needs
/// a ticker. During handoff they occupy the same slot, never two stacked slots.
class ChatViewport extends StatefulWidget {
  const ChatViewport({
    super.key,
    required this.timeline,
    required this.footer,
    this.panel,
  });

  final Widget timeline;
  final Widget footer;
  final Widget? panel;

  @override
  State<ChatViewport> createState() => _ChatViewportState();
}

class _ChatViewportState extends State<ChatViewport> {
  bool _panelHasFocus = false;
  double _handoffInset = 0;

  @override
  void didUpdateWidget(ChatViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.panel == null && widget.panel != null) {
      _handoffInset = MediaQuery.viewInsetsOf(context).bottom;
    } else if (widget.panel == null) {
      _panelHasFocus = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final open = widget.panel != null;
    final reduced =
        NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context) ||
        NChatPerformance.watch(context) == NChatTier.lite;
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = bounds.maxHeight;
        final target = (height * .42).clamp(164.0, 380.0);
        // A search field *inside* the picker owns the keyboard: keep the picker
        // mounted and scrollable above it, instead of destroying its focus.
        final searchInset = _panelHasFocus ? keyboard : 0.0;
        final room = math.max(0.0, height - searchInset);
        final footerReserve =
            AppSpacing.touchTarget +
            AppSpacing.lg +
            MediaQuery.viewPaddingOf(context).bottom;
        final panelHeight = math.min(
          target,
          math.max(0.0, room - footerReserve),
        );
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: open ? 1.0 : 0.0),
          curve: open ? AppAnimations.curve : Curves.easeInCubic,
          duration: reduced ? Duration.zero : NChatTokens.normal,
          child: open
              ? Focus(
                  canRequestFocus: false,
                  onFocusChange: (focused) {
                    if (mounted &&
                        widget.panel != null &&
                        _panelHasFocus != focused) {
                      setState(() => _panelHasFocus = focused);
                    }
                  },
                  child: widget.panel!,
                )
              : null,
          builder: (context, progress, panel) {
            final start = open ? math.min(_handoffInset, target) : 0.0;
            final tray = math.min(
              panelHeight,
              start + (target - start) * progress,
            );
            final bottom = math.min(
              height,
              math.max(keyboard, tray + searchInset),
            );
            return Column(
              children: [
                Expanded(child: widget.timeline),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(0.0, height - bottom),
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    reverse: true,
                    physics: const ClampingScrollPhysics(),
                    child: MediaQuery.removePadding(
                      context: context,
                      removeBottom: open || keyboard > 0,
                      child: widget.footer,
                    ),
                  ),
                ),
                SizedBox(
                  height: bottom,
                  width: double.infinity,
                  child: panel == null
                      ? null
                      : ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topCenter,
                            minHeight: math.max(164.0, panelHeight),
                            maxHeight: math.max(164.0, panelHeight),
                            child: Opacity(
                              opacity: reduced ? 1 : progress.clamp(0.0, 1.0),
                              child: panel,
                            ),
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
