import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';

class BatteryMonitorService extends ChangeNotifier {
  BatteryMonitorService._();

  static final BatteryMonitorService instance = BatteryMonitorService._();

  static const int lowBatteryThreshold = 20;
  static const Duration pollInterval = Duration(minutes: 2);

  final Battery _battery = Battery();
  StreamSubscription<BatteryState>? _stateSub;
  Timer? _poll;
  bool _started = false;

  void start() {
    if (_started || !(Platform.isAndroid || Platform.isIOS)) return;
    _started = true;
    unawaited(_check());
    _stateSub = _battery.onBatteryStateChanged.listen((_) => _check());
    _poll = Timer.periodic(pollInterval, (_) => _check());
  }

  Future<void> _check() async {
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      final low = level > 0 &&
          level <= lowBatteryThreshold &&
          state != BatteryState.charging &&
          state != BatteryState.full;
      if (low != isLowBattery) {
        isLowBattery = low;
        notifyListeners();
      }
    } catch (err) {
      Logs.app.log('battery monitor check failed: $err');
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}
