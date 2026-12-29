import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/animations/nova_motion.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';

/// One row in a [FluentContextMenu].
class FluentMenuEntry {
  const FluentMenuEntry({
    required this.icon,
    required this.label,
    required this.onTap,
    this.chevron = false,
    this.destructive = false,
    this.dividerAbove = false,
  });

  final Object icon;
  final String label;
  final VoidCallback onTap;
  final bool chevron;
  final bool destructive;
  final bool dividerAbove;
}

/// Anchored dropdown card — a dark rounded menu that pops up next to the
/// tapped point (e.g. a "⋮" button) instead of a full-width bottom sheet.
/// Used for the chat overflow menu, conversation context menus, call log
/// entries, and request comment actions, so they all share one look.
class FluentContextMenu {
  static Future<void> show(
    BuildContext context, {
    required Offset position,
    required List<FluentMenuEntry> entries,
    Widget? header,
  }) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      _FluentMenuRoute(
        reduced: AppAnimations.disabled(context),
        position: position,
        entries: entries,
        header: header,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
      ),
    );
  }
}

class _FluentMenuRoute extends PopupRoute<void> {
  _FluentMenuRoute({
    required this.position,
    required this.entries,
    required this.header,
    required this.barrierLabel,
    required this.reduced,
  });

  final Offset position;
  final List<FluentMenuEntry> entries;
  final Widget? header;

  final bool reduced;
  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => AppTokens.scrim;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration =>
      reduced ? Duration.zero : NovaMotion.settle;

  @override
  Duration get reverseTransitionDuration =>
      reduced ? Duration.zero : AppAnimations.fast;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _FluentMenuLayer(
      reduced: reduced,
      position: position,
      entries: entries,
      header: header,
      animation: animation,
    );
  }
}

class _FluentMenuLayer extends StatefulWidget {
  const _FluentMenuLayer({
    required this.position,
    required this.entries,
    required this.header,
    required this.animation,
    required this.reduced,
  });

  final bool reduced;
  final Offset position;
  final List<FluentMenuEntry> entries;
  final Widget? header;
  final Animation<double> animation;

  @override
  State<_FluentMenuLayer> createState() => _FluentMenuLayerState();
}

class _FluentMenuLayerState extends State<_FluentMenuLayer> {
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: widget.animation,
    curve: const Interval(0, .55, curve: AppAnimations.enter),
    reverseCurve: AppAnimations.curve,
  );

  late final Animation<double> _scale = Tween<double>(
    begin: 0.9,
    end: 1,
  ).animate(widget.animation.drive(CurveTween(curve: NovaMotion.spring)));

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  void _run(FluentMenuEntry entry) {
    Navigator.of(context).pop();
    entry.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final media = MediaQuery.of(context);
    final size = media.size;
    final fromRight = widget.position.dx > size.width / 2;
    final fromBottom = widget.position.dy > size.height / 2;
    final rows = <Widget>[];
    if (widget.header != null) {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: widget.header!,
        ),
      );
      rows.add(const _FluentMenuDivider());
    }
    for (final entry in widget.entries) {
      if (entry.dividerAbove) rows.add(const _FluentMenuDivider());
      rows.add(_FluentMenuRow(entry: entry, onTap: () => _run(entry)));
    }

    final card = Container(
      decoration: BoxDecoration(
        color: palette.sheet,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: palette.stroke),
        boxShadow: AppTokens.shadow(2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );

    return CustomSingleChildLayout(
      delegate: _FluentMenuLayoutDelegate(
        position: widget.position,
        padding: media.padding.copyWith(
          bottom: math.max(media.padding.bottom, media.viewInsets.bottom),
        ),
      ),
      child: widget.reduced || AppAnimations.disabled(context)
          ? card
          : FadeTransition(
              opacity: _curve,
              child: ScaleTransition(
                scale: _scale,
                alignment: Alignment(fromRight ? 1 : -1, fromBottom ? 1 : -1),
                child: card,
              ),
            ),
    );
  }
}

class _FluentMenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _FluentMenuLayoutDelegate({
    required this.position,
    required this.padding,
  });

  final Offset position;
  final EdgeInsets padding;

  static const double _margin = 8;
  static const double _maxWidth = 272;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(
      _maxWidth,
      constraints.maxWidth - padding.horizontal - _margin * 2,
    );
    final height =
        constraints.maxHeight - _margin * 2 - padding.top - padding.bottom;
    return BoxConstraints(
      minWidth: math.max(0.0, width),
      maxWidth: math.max(0.0, width),
      maxHeight: math.max(0.0, height),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final rightLimit = size.width - padding.right - _margin;
    var x = position.dx;
    if (x + childSize.width > rightLimit) x = position.dx - childSize.width;
    final leftLimit = padding.left + _margin;
    x = x.clamp(leftLimit, math.max(leftLimit, rightLimit - childSize.width));

    final topLimit = _margin + padding.top;
    final bottomLimit = size.height - _margin - padding.bottom;
    var y = position.dy;
    if (y + childSize.height > bottomLimit) y = position.dy - childSize.height;
    final maxY = math.max(topLimit, bottomLimit - childSize.height);
    y = y.clamp(topLimit, maxY);

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _FluentMenuLayoutDelegate oldDelegate) =>
      oldDelegate.position != position || oldDelegate.padding != padding;
}

class _FluentMenuDivider extends StatelessWidget {
  const _FluentMenuDivider();

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: context.appColors.stroke);
  }
}

class _FluentMenuRow extends StatelessWidget {
  const _FluentMenuRow({required this.entry, required this.onTap});

  final FluentMenuEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final color = entry.destructive ? palette.danger : palette.text;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            AppIcon(entry.icon, size: AppIconSize.md, color: color),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                entry.label,
                style: palette.typography.body.copyWith(
                  color: color,
                  fontSize: 14.5,
                ),
              ),
            ),
            if (entry.chevron) ...[
              const SizedBox(width: AppSpacing.sm),
              AppIcon(
                AppIcons.arrowRight01,
                size: AppIconSize.sm,
                color: palette.textSub,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
