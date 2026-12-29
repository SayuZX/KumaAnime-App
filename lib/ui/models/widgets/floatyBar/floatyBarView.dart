import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/models/widgets/tabStage.dart';
import 'package:kumaanime/ui/models/widgets/floatyBar/controller.dart';

class FloatyBarView extends StatefulWidget {
  final Widget Function(int index) pageBuilder;
  final FloatyBottomBarController controller;
  const FloatyBarView({
    super.key,
    required this.pageBuilder,
    required this.controller,
  });

  @override
  State<FloatyBarView> createState() => _FloatyBarViewState();
}

class _FloatyBarViewState extends State<FloatyBarView> {
  final _pages = <int, Widget>{};

  @override
  void didUpdateWidget(FloatyBarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _pages.clear();
    } else if (oldWidget.pageBuilder != widget.pageBuilder) {
      _pages.updateAll((index, _) => widget.pageBuilder(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.controller.currentIndexNotifier,
      builder: (context, index, _) {
        _pages.putIfAbsent(index, () => widget.pageBuilder(index));
        return TabStage(
          index: index,
          children: [
            for (var i = 0; i < widget.controller.length; ++i)
              _pages[i] ?? const SizedBox.shrink(),
          ],
        );
      },
    );
  }
}
