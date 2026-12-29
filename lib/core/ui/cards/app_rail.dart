import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/buttons/app_icon_button.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

class AppSectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final double gutter;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const AppSectionHeading({
    super.key,
    required this.title,
    this.subtitle,
    required this.gutter,
    this.actionLabel,
    this.onAction,
    this.onPrevious,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final label = Semantics(
      header: true,
      child: Text(
        title,
        style: palette.typography.title.copyWith(
          fontSize: gutter >= 24 ? 21 : 18,
          letterSpacing: -.35,
        ),
      ),
    );
    final heading = subtitle?.isNotEmpty == true
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label,
              Text(subtitle!, style: palette.typography.caption),
            ],
          )
        : label;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (actionLabel != null && onAction != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: palette.accent),
            onPressed: onAction,
            child: Text(
              actionLabel!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: palette.typography.caption.copyWith(
                color: palette.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (onPrevious != null) ...[
          AppIconButton(
            tooltip: MaterialLocalizations.of(context).previousPageTooltip,
            onPressed: onPrevious,
            icon: Icons.arrow_back_rounded,
          ),
          AppIconButton(
            tooltip: MaterialLocalizations.of(context).nextPageTooltip,
            onPressed: onNext,
            icon: Icons.arrow_forward_rounded,
          ),
        ],
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        onAction == null && onPrevious == null
            ? AppSpacing.sectionGap
            : AppSpacing.xs,
        gutter,
        onAction == null && onPrevious == null ? AppSpacing.sm : AppSpacing.xs,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasActions = onAction != null || onPrevious != null;
          if (!hasActions) return heading;
          if (constraints.maxWidth < 268 ||
              MediaQuery.textScalerOf(context).scale(16) > 24) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FittedBox(fit: BoxFit.scaleDown, child: actions),
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: heading),
              const SizedBox(width: 12),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class AppRail extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final double gutter;
  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  const AppRail({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    required this.gutter,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  State<AppRail> createState() => _AppRailState();
}

class _AppRailState extends State<AppRail> {
  final ScrollController _controller = ScrollController();

  void _move(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target =
        (position.pixels + position.viewportDimension * 0.8 * direction)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    if (MediaQuery.disableAnimationsOf(context) ||
        AppAnimations.slow == Duration.zero) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: AppAnimations.slow,
        curve: AppAnimations.curve,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final showArrows = constraints.maxWidth >= 700 && widget.itemCount > 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSectionHeading(
              title: widget.title,
              subtitle: widget.subtitle,
              gutter: widget.gutter,
              actionLabel: widget.actionLabel,
              onAction: widget.onAction,
              onPrevious: showArrows ? () => _move(-1) : null,
              onNext: showArrows ? () => _move(1) : null,
            ),
            SizedBox(
              height: widget.height,
              child: ListView.separated(
                controller: _controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: widget.gutter),
                itemCount: widget.itemCount,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: widget.itemBuilder,
                primary: false,
              ),
            ),
          ],
        );
      },
    );
  }
}
