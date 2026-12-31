import 'dart:async';

import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';

/// Only the visible duration label ticks. Elapsed time belongs to the call
/// session, so returning from the background never loses time or pauses audio.
class CallClock extends StatefulWidget {
  const CallClock({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  State<CallClock> createState() => _CallClockState();
}

class _CallClockState extends State<CallClock> {
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (NChatPerformance.active(context)) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
