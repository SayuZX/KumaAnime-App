import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

/// Preserves navigators and scroll state without ticking offstage animations.
class TabStage extends StatefulWidget {
  const TabStage({super.key, required this.index, required this.children});
  final int index;
  final List<Widget> children;

  @override
  State<TabStage> createState() => _TabStageState();
}

class _TabStageState extends State<TabStage>
    with SingleTickerProviderStateMixin {
  late final _entry = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(TabStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      if (AppAnimations.disabled(context)) {
        _entry.value = 1;
      } else {
        _entry.duration = NovaMotion.duration(context, NovaMotion.content);
        _entry.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = !AppAnimations.disabled(context);
    return cinemaEntry(
      context,
      _entry,
      IndexedStack(
        index: widget.index,
        children: [
          for (final (index, child) in widget.children.indexed)
            TickerMode(
              enabled: index == widget.index,
              child: HeroMode(
                enabled: index == widget.index && motion,
                child: ExcludeFocus(
                  excluding: index != widget.index,
                  child: child,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
