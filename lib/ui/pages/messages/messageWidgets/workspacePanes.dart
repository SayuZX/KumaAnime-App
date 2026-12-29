import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

/// Uses the space left by the navigation rail, not the whole window. Keep the
/// room keyed in the same row across resize so its composer and scroll survive.
class WorkspacePanes extends StatelessWidget {
  const WorkspacePanes({
    super.key,
    required this.inbox,
    required this.empty,
    required this.roomBuilder,
    required this.profile,
    required this.onClose,
  });

  final Widget inbox;
  final Widget empty;
  final Widget Function(bool split)? roomBuilder;
  final Widget? profile;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth;
        final largeText = MediaQuery.textScalerOf(context).scale(14) >= 20;
        final minInbox = largeText ? 392.0 : 352.0;
        final minRoom = largeText ? 488.0 : 408.0;
        final split = width >= minInbox + minRoom;
        final inboxWidth = split
            ? (width * .34).clamp(minInbox, 424.0).toDouble()
            : width;
        final room = roomBuilder;
        final showList = split || room == null;
        final profileWidth = (width * .25).clamp(312.0, 368.0).toDouble();
        final inlineProfile =
            profile != null && width - inboxWidth - profileWidth - 2 >= minRoom;
        final cover = profile != null && !inlineProfile;
        final divider = VerticalDivider(
          width: 1,
          color: context.appColors.stroke,
        );
        return PopScope(
          canPop: room == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && room != null) onClose();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeFocus(
                excluding: cover,
                child: ExcludeSemantics(
                  excluding: cover,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showList)
                        SizedBox(
                          width: inboxWidth,
                          child: _Pane(child: inbox),
                        ),
                      if (split) divider,
                      if (room != null || split)
                        Expanded(
                          key: const ValueKey('conversation'),
                          child: TickerMode(
                            enabled: !cover,
                            child: _Pane(
                              child: _conversation(context, room, split),
                            ),
                          ),
                        ),
                      if (inlineProfile) ...[
                        divider,
                        SizedBox(
                          width: profileWidth,
                          child: _Pane(child: profile!),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (cover) _Pane(child: profile!),
            ],
          ),
        );
      },
    );
  }

  Widget _conversation(
    BuildContext context,
    Widget Function(bool)? room,
    bool split,
  ) {
    if (room == null) return empty;
    final page = room(split);
    // An entrance only: don't keep another room's subscriptions, focus or
    // read acknowledgements alive during a switch.
    final offset = Directionality.of(context) == TextDirection.rtl
        ? -0.08
        : 0.08;
    return TweenAnimationBuilder<double>(
      key: ValueKey(page.key),
      tween: Tween(begin: 0, end: 1),
      duration: AppAnimations.disabled(context)
          ? Duration.zero
          : AppAnimations.normal,
      curve: AppAnimations.enter,
      child: page,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: FractionalTranslation(
          translation: Offset(split ? 0 : offset * (1 - value), 0),
          child: child,
        ),
      ),
    );
  }
}

class _Pane extends StatelessWidget {
  const _Pane({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(size: bounds.biggest),
          child: RepaintBoundary(child: FocusTraversalGroup(child: child)),
        );
      },
    );
  }
}
