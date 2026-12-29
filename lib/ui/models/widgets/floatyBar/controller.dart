import 'package:material_ui/material_ui.dart';

class FloatyBottomBarController {
  final int length;
  final ValueNotifier<int> currentIndexNotifier;

  int get currentIndex => currentIndexNotifier.value;

  set currentIndex(int index) {
    RangeError.checkValueInInterval(index, 0, length - 1);
    currentIndexNotifier.value = index;
  }

  FloatyBottomBarController({
    required this.length,
    int initialIndex = 0,
  }) : currentIndexNotifier = ValueNotifier<int>(initialIndex);
}
