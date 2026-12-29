import 'dart:async';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart';
import 'package:material_ui/material_ui.dart';

/// A seek preview or held speed temporarily covers the last timed indicator.
class WatchGestureFeedback extends ChangeNotifier {
  Timer? _timer;
  int _skips = 0;
  double? _volume;
  double? _brightness;
  int? _seekMs;

  int? get seekMs => _seekMs;
  set seekMs(int? value) {
    if (_seekMs == value) return;
    _seekMs = value;
    notifyListeners();
  }

  void skip({required bool forward}) {
    _volume = null;
    _brightness = null;
    _skips = forward ? (_skips > 0 ? _skips + 1 : 1) : (_skips < 0 ? _skips - 1 : -1);
    _showFor(const Duration(milliseconds: 500));
  }

  void level({double? volume, double? brightness}) {
    _skips = 0;
    _volume = volume;
    _brightness = brightness;
    _showFor(const Duration(seconds: 2));
  }

  void _showFor(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, _hideIndicator);
    notifyListeners();
  }

  void _hideIndicator() {
    _timer = null;
    _volume = null;
    _brightness = null;
    _skips = 0;
    notifyListeners();
  }

  void reset() {
    if (_timer == null && _seekMs == null) return;
    _timer?.cancel();
    _seekMs = null;
    _hideIndicator();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class WatchGestureIndicator extends StatelessWidget {
  const WatchGestureIndicator({super.key, required this.feedback, this.heldSpeed});

  final WatchGestureFeedback feedback;
  final double? heldSpeed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: feedback,
    builder: (context, _) {
      final level = feedback._volume ?? feedback._brightness;
      final skips = feedback._skips;
      final IconData icon;
      final String label;
      var alignment = const Alignment(0, -.68);
      if (feedback.seekMs case final position?) {
        icon = Icons.swap_horiz_rounded;
        label = getFormattedTime(position ~/ 1000);
      } else if (heldSpeed != null) {
        icon = Icons.speed_rounded;
        label = '$heldSpeed×';
      } else if (level != null) {
        icon = feedback._volume == null
            ? Icons.light_mode_rounded
            : level == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded;
        label = '${(level * 100).round()}%';
      } else if (skips != 0) {
        final forward = skips > 0;
        icon = forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded;
        final seconds = (currentUserSettings?.skipDuration ?? 10) * skips.abs();
        label = '${forward ? '+' : '−'}${seconds}s';
        alignment = Alignment(forward ? .7 : -.7, 0);
      } else {
        return const SizedBox.shrink();
      }
      return IgnorePointer(
        child: SafeArea(
          child: Align(
            alignment: alignment,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(28)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 20, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(label, style: AppTypography.bodyStrong.copyWith(color: Colors.white)),
                ]),
              ),
            ),
          ),
        ),
      );
    },
  );
}
