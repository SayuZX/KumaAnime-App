import 'dart:math' as math;

import 'package:kumaanime/core/ui/tiles/tiles.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Scaffold measures the entire bottom stack before laying out its extended
/// body. Descendants get that actual height in MediaQuery.padding.bottom,
/// including the device inset exactly once, even as player metadata reflows.
class NovaScaffold extends StatelessWidget {
  const NovaScaffold({
    super.key,
    required this.body,
    this.navigation,
    this.player,
    this.leadingInset = 0,
  });

  final Widget body;
  final Widget? navigation, player;
  final double leadingInset;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final dock = keyboard ? null : navigation;
    return Scaffold(
      extendBody: true,
      body: body,
      bottomNavigationBar: dock == null && player == null
          ? null
          : Padding(
              padding: EdgeInsetsDirectional.only(start: leadingInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (player != null)
                    Offstage(
                      offstage: keyboard,
                      child: TickerMode(
                        enabled: !keyboard,
                        child: SafeArea(
                          top: false,
                          bottom: dock == null,
                          child: player!,
                        ),
                      ),
                    ),
                  ?dock,
                ],
              ),
            ),
    );
  }
}

class NovaSection extends StatelessWidget {
  const NovaSection({
    super.key,
    required this.title,
    required this.child,
    this.action,
    this.footer,
  });

  final String title;
  final Widget child;
  final Widget? action, footer;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sectionGap),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        Row(
          children: [
            Expanded(
              child: FluentSectionHeader(
                title: title,
                padding: EdgeInsets.zero,
              ),
            ),
            ?action,
          ],
        ),
        child,
        ?footer,
      ],
    ),
  );
}

/// Equal visual columns with balanced rows rather than a stranded last action.
class NovaActionGroup extends StatelessWidget {
  const NovaActionGroup({
    super.key,
    required this.children,
    this.maxColumns = 4,
    this.minWidth = 68,
    this.runSpacing = AppSpacing.sm,
  }) : assert(maxColumns > 0 && minWidth >= AppSpacing.touchTarget);

  final List<Widget> children;
  final int maxColumns;
  final double minWidth, runSpacing;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final scale = math.max(
          1.0,
          MediaQuery.textScalerOf(context).scale(12) / 12,
        );
        final capacity = (box.maxWidth / (minWidth * scale)).floor().clamp(
          1,
          maxColumns,
        );
        final rows = (children.length / capacity).ceil();
        final columns = (children.length / rows).ceil();
        return Wrap(
          runSpacing: runSpacing,
          alignment: WrapAlignment.center,
          children: [
            for (final child in children)
              SizedBox(width: box.maxWidth / columns, child: child),
          ],
        );
      },
    );
  }
}
