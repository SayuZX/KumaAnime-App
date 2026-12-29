import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class PlayerChromeLayout {
  const PlayerChromeLayout({required this.width, required this.compact});

  final double width;
  final bool compact;

  static bool isCompact(Size safeSize, EdgeInsets insets) =>
      safeSize.width < 480 ||
      safeSize.height - (insets.top - insets.bottom).abs() < 296;

  static double captionClearance(Size safeSize, EdgeInsets insets) =>
      isCompact(safeSize, insets) ? 50 : 104;
}

/// Keep transport centered on the video, independent of tray height, title
/// wrapping, and asymmetric cutouts. Only the controls consume safe insets.
class PlayerChromeFrame extends StatelessWidget {
  const PlayerChromeFrame({
    super.key,
    required this.top,
    required this.center,
    required this.bottom,
    this.compact = false,
  });

  final Widget Function(PlayerChromeLayout layout) top;
  final Widget Function(PlayerChromeLayout layout) center;
  final Widget Function(PlayerChromeLayout layout) bottom;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final height = box.maxHeight;
          if (width <= 0 || height <= 0) return const SizedBox.shrink();
          final cx = (width + padding.right - padding.left) / 2;
          final cy = (height + padding.bottom - padding.top) / 2;
          final small =
              compact || PlayerChromeLayout.isCompact(box.biggest, padding);
          final gutter = small ? 6.0 : 16.0;
          final vertical = small ? 2.0 : 8.0;
          final barHeight = small ? 48.0 : 96.0;
          final scale = math.min(1.0, math.min(width / 172, height / 160));
          final layout = PlayerChromeLayout(
            width: width / scale - gutter * 2,
            compact: small,
          );
          final clearance = math.min(
            height / 2,
            (barHeight + vertical + (small ? 28 : 34)) * scale,
          );
          final centerY = cy.clamp(clearance, height - clearance);
          final centerX = cx.clamp(width * .35, width * .65);
          final centerWidth = 2.0 * math.min(centerX, width - centerX);
          final centerHeight =
              2.0 *
              (math.min(centerY, height - centerY) -
                  (barHeight + vertical) * scale);

          Widget bar(Widget child, double h) => scale == 1
              ? child
              : SizedBox(
                  height: h * scale,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: layout.width,
                      height: h,
                      child: child,
                    ),
                  ),
                );

          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: gutter * scale,
                right: gutter * scale,
                top: vertical * scale,
                child: SizedBox(
                  height: 48 * scale,
                  child: bar(top(layout), 48),
                ),
              ),
              Positioned(
                left: centerX - centerWidth / 2,
                width: centerWidth,
                top: centerY - centerHeight / 2,
                height: centerHeight,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: center(
                      PlayerChromeLayout(width: centerWidth, compact: small),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: gutter * scale,
                right: gutter * scale,
                bottom: vertical * scale,
                child: SizedBox(
                  height: barHeight * scale,
                  child: bar(bottom(layout), barHeight),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
