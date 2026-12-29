import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../animations/opening_motion.dart';

/// A single frame clock. If startup is slow, consume the beat only once,
/// sleep without scheduling frames, then dive from the size already on screen.
class OpeningController extends ChangeNotifier {
  OpeningController(TickerProvider vsync, this._onComplete) {
    _ticker = vsync.createTicker(_tick);
  }

  final VoidCallback _onComplete;
  late final Ticker _ticker;
  final _scale = ValueNotifier(OpeningMotion.pageScale(0));
  late final pageScale = Animation<double>.fromValueListenable(_scale);
  int _counted = 0;
  int _last = 0;
  bool _ready = false;
  bool _skip = false;
  double _settle = 0;
  double _dive = 0;

  double get surface => OpeningMotion.surfaceAt(_counted);
  double get settle => _settle;
  double get dive => _dive;
  int get _limit => _ready ? OpeningMotion.end : OpeningMotion.diveStart;
  bool get complete => _ready && (_skip || _counted == OpeningMotion.end);

  void sync({
    required bool ready,
    required bool preferencesReady,
    required bool reduceMotion,
  }) {
    if (complete) return;
    _ready = ready;
    _skip |= reduceMotion;
    if (_skip || !preferencesReady || _counted >= _limit) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _last = 0;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final now = elapsed.inMicroseconds;
    final delta = math.min(now - _last, OpeningMotion.maxFrame);
    _last = now;
    _counted = math.min(_counted + delta, _limit);
    if (_counted == _limit) _ticker.stop();
    if (complete) {
      _dive = 1;
      _scale.value = 1;
      _onComplete();
      return;
    }

    final settle = OpeningMotion.settleAt(_counted);
    final dive = OpeningMotion.diveAt(_counted);
    if (settle == _settle && dive == _dive) return;
    _settle = settle;
    if (dive != _dive) {
      _dive = dive;
      _scale.value = OpeningMotion.pageScale(dive);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scale.dispose();
    super.dispose();
  }
}
