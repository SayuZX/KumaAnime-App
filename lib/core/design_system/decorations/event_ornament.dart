import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'event_decoration.dart';

/// Compact remote-event mark for non-banner cards.
class NovaEventOrnament extends StatelessWidget {
  const NovaEventOrnament({super.key, this.event});

  final NovaEventDecoration? event;

  @override
  Widget build(BuildContext context) {
    final selected = event ?? context.eventDecoration;
    if (selected == null || selected.bannerOnly) return const SizedBox.shrink();
    final provider = fluentImageProvider(selected.artwork?.toString());
    final fallback = Icon(
      Icons.auto_awesome_rounded,
      size: 20,
      color: selected.color ?? context.appColors.accent,
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: 20,
          child: provider == null
              ? fallback
              : TickerMode(
                  enabled: context.animateEvent &&
                      !AppAnimations.disabled(context) &&
                      !MediaQuery.accessibleNavigationOf(context) &&
                      ModalRoute.isCurrentOf(context) != false,
                  child: Image(
                    image: ResizeImage(
                      provider,
                      width: 20,
                      height: 20,
                      useLogicalSize: true,
                      policy: ResizeImagePolicy.fit,
                    ),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => fallback,
                  ),
                ),
        ),
      ),
    );
  }
}
