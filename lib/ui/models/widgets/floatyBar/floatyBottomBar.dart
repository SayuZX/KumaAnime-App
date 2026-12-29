import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/floatyBar/controller.dart';
import 'package:material_ui/material_ui.dart';

class FloatyBarItem {
  final String title;
  final IconData icon;

  const FloatyBarItem({required this.title, required this.icon});
}

class FloatyBottomBar extends StatefulWidget {
  final List<FloatyBarItem> items;
  final FloatyBottomBarController controller;
  final double height;
  final double bottomPadding;
  final Color backgroundColor;
  final Color accentColor;
  final Duration animationDuration;
  final double detachGap;
  final double outerRadius;
  final double activeRadius;

  const FloatyBottomBar({
    super.key,
    required this.items,
    required this.controller,
    this.height = 50,
    this.bottomPadding = 10,
    required this.backgroundColor,
    required this.accentColor,
    this.animationDuration = const Duration(milliseconds: 200),
    this.detachGap = 5,
    this.outerRadius = 20,
    this.activeRadius = 20,
  });

  @override
  State<FloatyBottomBar> createState() => _FloatyBottomBarState();
}

class _FloatyBottomBarState extends State<FloatyBottomBar> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.controller.currentIndex;
    widget.controller.currentIndexNotifier.addListener(
      _onControllerIndexChanged,
    );
  }

  @override
  void dispose() {
    widget.controller.currentIndexNotifier.removeListener(
      _onControllerIndexChanged,
    );
    super.dispose();
  }

  void _onControllerIndexChanged() {
    final newIndex = widget.controller.currentIndex;
    if (newIndex != _currentIndex) {
      setState(() => _currentIndex = newIndex);
    }
  }

  void _onItemTap(int index) {
    if (index == _currentIndex) return;
    setState(() {
      _currentIndex = index;
      widget.controller.currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final lastIndex = widget.items.length - 1;

    bool hasGapBetween(int leftIndex, int rightIndex) {
      if (leftIndex < 0 || rightIndex > lastIndex) return false;
      final leftIsActive = leftIndex == _currentIndex;
      final rightIsActive = rightIndex == _currentIndex;
      return leftIsActive != rightIsActive;
    }

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset + widget.bottomPadding),
      child: Align(
        heightFactor: 1,
        alignment: Alignment.bottomCenter,
        child: Container(
          decoration: BoxDecoration(
            color: widget.backgroundColor,
            borderRadius: BorderRadius.circular(widget.outerRadius + 2),
          ),
          padding: EdgeInsets.all(5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List.generate(widget.items.length, (i) {
              final isActive = i == _currentIndex;
              final hasLeftGap = i > 0 && hasGapBetween(i - 1, i);
              final hasRightGap = i < lastIndex && hasGapBetween(i, i + 1);
              final leftNeighborIsActive = i > 0 && (i - 1) == _currentIndex;
              final rightNeighborIsActive =
                  i < lastIndex && (i + 1) == _currentIndex;
              final segmentRadius = Radius.circular(
                isActive ? widget.activeRadius : widget.outerRadius,
              );
              final activeFacingCornerRadius = Radius.circular(
                widget.outerRadius / 2,
              );

              return GestureDetector(
                onTap: () => _onItemTap(i),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: AppAnimations.disabled(context)
                      ? Duration.zero
                      : widget.animationDuration,
                  curve: AppAnimations.curve,
                  height: widget.height,
                  margin: EdgeInsets.only(
                    left: hasLeftGap ? widget.detachGap / 2 : 0,
                    right: hasRightGap ? widget.detachGap / 2 : 0,
                  ),
                  decoration: BoxDecoration(
                    color: (isActive ? widget.accentColor : Colors.transparent),
                    borderRadius: BorderRadius.only(
                      topLeft: (!isActive && leftNeighborIsActive)
                          ? activeFacingCornerRadius
                          : (i == 0 || hasLeftGap)
                          ? segmentRadius
                          : Radius.zero,
                      bottomLeft: (!isActive && leftNeighborIsActive)
                          ? activeFacingCornerRadius
                          : (i == 0 || hasLeftGap)
                          ? segmentRadius
                          : Radius.zero,
                      topRight: (!isActive && rightNeighborIsActive)
                          ? activeFacingCornerRadius
                          : (i == lastIndex || hasRightGap)
                          ? segmentRadius
                          : Radius.zero,
                      bottomRight: (!isActive && rightNeighborIsActive)
                          ? activeFacingCornerRadius
                          : (i == lastIndex || hasRightGap)
                          ? segmentRadius
                          : Radius.zero,
                    ),
                  ),
                  padding: EdgeInsets.symmetric(horizontal: isActive ? 16 : 18),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isActive)
                        AppIcon(
                          widget.items[i].icon,
                          size: AppIconSize.nav,
                          semanticLabel: widget.items[i].title,
                          color: palette.textSub,
                        ),
                      AppAnimatedSize(
                        duration: widget.animationDuration,
                        curve: Curves.easeInOut,
                        child: isActive
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // const SizedBox(width: 8),
                                  Text(
                                    widget.items[i].title,
                                    style: TextStyle(
                                      color: palette.onAccent,
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
