import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

/// The anchor is the full-width message row in root Navigator coordinates.
class ChatMessageMenu extends PopupRoute<void> {
  ChatMessageMenu({
    required this.anchor,
    required this.mine,
    required this.barrierLabel,
    required this.bubble,
    required this.reactions,
    required this.actions,
    required this.reduced,
    required this.onSelected,
    this.changes,
    this.stillAllowed,
  });

  final Rect anchor;
  final bool mine;
  final Widget bubble;
  final WidgetBuilder? reactions;
  final List<FluentMenuEntry> actions;
  final bool reduced;
  final ValueChanged<FluentMenuEntry> onSelected;
  final Listenable? changes;
  final bool Function()? stillAllowed;

  @override
  void install() {
    super.install();
    changes?.addListener(_dismissIfStale);
  }

  void _dismissIfStale() {
    if (!isCurrent || stillAllowed?.call() != false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isCurrent && stillAllowed?.call() == false) navigator?.pop();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    changes?.removeListener(_dismissIfStale);
    super.dispose();
  }

  @override
  final String barrierLabel;
  @override
  Color get barrierColor => AppTokens.scrim;
  @override
  bool get barrierDismissible => true;
  @override
  Duration get transitionDuration =>
      reduced ? Duration.zero : NovaMotion.settle;
  @override
  Duration get reverseTransitionDuration =>
      reduced ? Duration.zero : NChatTokens.fast;
  @override
  Curve get barrierCurve => const Interval(0, .55, curve: Curves.easeOut);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final padding = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final side = mine
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart;
    final pivot = side.resolve(Directionality.of(context));
    final motion = animation.drive(CurveTween(curve: NovaMotion.spring));
    final opacity = animation.drive(CurveTween(curve: barrierCurve));
    final space = padding.copyWith(bottom: math.max(keyboard, padding.bottom));
    final available = math.max(
      0.0,
      MediaQuery.sizeOf(context).height - space.vertical,
    );
    return CustomSingleChildLayout(
      delegate: _MessagePlacement(anchor, space, reactions != null),
      child: FadeTransition(
        opacity: opacity,
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (reactions != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: Align(
                    alignment: side,
                    child: ScaleTransition(
                      scale: motion.drive(Tween(begin: .7, end: 1.0)),
                      alignment: pivot,
                      child: reactions!(context),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              IgnorePointer(
                child: Material(
                  type: MaterialType.transparency,
                  child: ScaleTransition(
                    scale: motion.drive(Tween(begin: 1.0, end: 1.015)),
                    alignment: pivot,
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: anchor.height > 0
                            ? math.min(1.0, available * .32 / anchor.height)
                            : 1,
                        child: RepaintBoundary(child: bubble),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: Align(
                  alignment: side,
                  child: ScaleTransition(
                    scale: motion.drive(Tween(begin: .86, end: 1.0)),
                    alignment: Alignment(pivot.x, -1),
                    child: _Actions(actions, (entry) {
                      if (stillAllowed?.call() != false) onSelected(entry);
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions(this.actions, this.onSelected);
  final List<FluentMenuEntry> actions;
  final ValueChanged<FluentMenuEntry> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      width: 244,
      child: Material(
        color: colors.layer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, action) in actions.indexed) ...[
              if (index > 0)
                Divider(
                  height: action.dividerAbove ? 6 : .5,
                  thickness: action.dividerAbove ? 6 : .5,
                  color: action.dividerAbove ? colors.layerAlt : colors.stroke,
                ),
              InkWell(
                onTap: () {
                  Navigator.of(context).pop();
                  onSelected(action);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.touchTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            action.label,
                            style: colors.typography.body.copyWith(
                              fontSize: 15,
                              color: action.destructive
                                  ? colors.danger
                                  : colors.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        AppIcon(
                          action.icon,
                          size: 18,
                          color: action.destructive
                              ? colors.danger
                              : colors.text,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MessagePlacement extends SingleChildLayoutDelegate {
  const _MessagePlacement(this.anchor, this.padding, this.hasReactions);
  final Rect anchor;
  final EdgeInsets padding;
  final bool hasReactions;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(
      anchor.width,
      math.max(0.0, constraints.maxWidth - padding.horizontal),
    );
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(
        0,
        constraints.maxHeight - padding.vertical - 2 * AppSpacing.sm,
      ),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final top = padding.top + AppSpacing.sm;
    final y =
        anchor.top -
        (hasReactions ? AppSpacing.touchTarget + AppSpacing.sm : 0);
    return Offset(
      anchor.left.clamp(
        padding.left,
        math.max(padding.left, size.width - childSize.width - padding.right),
      ),
      y.clamp(
        top,
        math.max(
          top,
          size.height - padding.bottom - AppSpacing.sm - childSize.height,
        ),
      ),
    );
  }

  @override
  bool shouldRelayout(_MessagePlacement oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.padding != padding ||
      oldDelegate.hasReactions != hasReactions;
}
