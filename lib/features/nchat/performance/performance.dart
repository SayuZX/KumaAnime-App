import 'dart:async';
import 'dart:io';
import 'dart:ui' show FlutterView, FramePhase, FrameTiming;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/app/batteryMonitorService.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart' show isLowBattery;
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

enum NChatTier { lite, balanced, high }

/// The engine pipelines build and raster work. Either stage can miss a vsync;
/// adding the two durations would penalize frames that met both deadlines.
class NChatPerformancePolicy {
  NChatTier _ceiling = NChatTier.balanced;
  NChatTier _tier = NChatTier.balanced;
  bool _lowBattery = false;
  bool _constrained = false;
  int _frames = 0, _slow = 0, _streak = 0;

  NChatTier get tier => _tier;
  bool get canSample => !_lowBattery && _ceiling != NChatTier.lite;

  void configureMemory(int megabytes) {
    _ceiling = switch (megabytes) {
      > 0 && <= 4096 => NChatTier.lite,
      >= 7168 => NChatTier.high,
      _ => NChatTier.balanced,
    };
    if (!_constrained || _tier.index > _ceiling.index) _tier = _ceiling;
    resetSamples();
  }

  void setLowBattery(bool low) {
    if (_lowBattery == low) return;
    _lowBattery = low;
    if (low) memoryPressure();
  }

  void memoryPressure() {
    _constrained = true;
    _tier = NChatTier.lite;
    resetSamples();
  }

  void resetSamples() {
    _frames = _slow = _streak = 0;
  }

  void sample(
    List<FrameTiming> timings, {
    required double refreshRate,
    int visibleSince = 0,
  }) {
    if (!canSample) return;
    final hz = refreshRate > 0 ? refreshRate : 60;
    final budget = (Duration.microsecondsPerSecond / hz).round();
    for (final timing in timings) {
      final start = timing.timestampInMicroseconds(FramePhase.buildStart);
      // Release builds can deliver a batch containing the previous route.
      if (start < visibleSince) continue;
      if (timing.timestampInMicroseconds(FramePhase.buildFinish) - start > budget ||
          timing.timestampInMicroseconds(FramePhase.rasterFinish) -
                  timing.timestampInMicroseconds(FramePhase.rasterStart) > budget) {
        _slow++;
      }
      if (++_frames < 60) continue;
      // Two windows at >=20% missed deadlines step down. Recovery takes eight
      // consecutive windows at <=5%, so an isolated transition cannot flap tiers.
      if (_slow >= 12 && _tier != NChatTier.lite) {
        _streak = _streak < 0 ? _streak - 1 : -1;
        if (_streak <= -2) {
          _constrained = true;
          _tier = NChatTier.values[_tier.index - 1];
          _streak = 0;
        }
      } else if (_slow <= 3 && _tier.index < _ceiling.index) {
        _streak = _streak > 0 ? _streak + 1 : 1;
        if (_streak >= 8) {
          _tier = NChatTier.values[_tier.index + 1];
          _streak = 0;
        }
      } else {
        _streak = 0;
      }
      _frames = _slow = 0;
    }
  }
}

abstract final class NChatPerformance {
  static final _tier = ValueNotifier(NChatTier.balanced);
  static ValueListenable<NChatTier> get tier => _tier;

  /// Subscribe at the leaf that renders the effect, not its page or list.
  static NChatTier watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<_TierScope>();
    return _tier.value;
  }

  static bool inChat(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ChatMarker>() != null;

  static NChatTier effectsTier(BuildContext context) =>
      inChat(context) ? watch(context) : NChatTier.high;

  /// Visibility is independent of the user's motion and accessibility choices.
  static bool active(BuildContext context) =>
      TickerMode.valuesOf(context).enabled &&
      (context.dependOnInheritedWidgetOfExactType<_Runtime>()?.foreground ?? true);
}

class _TierScope extends InheritedNotifier<ValueNotifier<NChatTier>> {
  _TierScope({required super.child}) : super(notifier: NChatPerformance._tier);
}

/// Mount once above the navigator. Routes share one observer and one sampler.
class NChatPerformanceScope extends StatefulWidget {
  const NChatPerformanceScope({super.key, required this.child});
  final Widget child;

  @override
  State<NChatPerformanceScope> createState() => _PerformanceState();
}

class _PerformanceState extends State<NChatPerformanceScope>
    with WidgetsBindingObserver {
  final _policy = NChatPerformancePolicy();
  final _settings = NChatSettings.instance;
  final _binding = WidgetsBinding.instance;
  late final _modeChanges = _settings.changes('performanceMode');
  late FlutterView _view;
  late bool _foreground;
  NChatTier? _manual;
  bool _probingStarted = false;
  bool _sampling = false;
  int _visible = 0;
  int _visibleSince = 0;
  Duration? _previousInterval;
  static const _chatInterval = Duration(milliseconds: 80);

  void _updateVisibility(bool enabled) {
    final controller = VisibilityDetectorController.instance;
    if (enabled && controller.updateInterval > _chatInterval) {
      _previousInterval = controller.updateInterval;
      controller.updateInterval = _chatInterval;
    } else if (!enabled && _previousInterval != null) {
      if (controller.updateInterval == _chatInterval) controller.updateInterval = _previousInterval!;
      _previousInterval = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _foreground = _binding.lifecycleState == null ||
        _binding.lifecycleState == AppLifecycleState.resumed;
    _binding.addObserver(this);
    _modeChanges.addListener(_readMode);
    BatteryMonitorService.instance.addListener(_batteryChanged);
    _policy.setLowBattery(isLowBattery);
    _readMode();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _view = View.of(context);
  }

  void _readMode() {
    _manual = switch (_settings.text('performanceMode')) {
      'lite' => NChatTier.lite,
      'balanced' => NChatTier.balanced,
      'high' => NChatTier.high,
      _ => null,
    };
    if (_manual == null && !_probingStarted) {
      _probingStarted = true;
      unawaited(_readMemory());
    }
    _publish();
  }

  Future<void> _readMemory() async {
    if (!(Platform.isAndroid || Platform.isIOS ||
        Platform.isWindows || Platform.isMacOS)) {
      return;
    }
    try {
      final info = await DeviceInfoPlugin().deviceInfo;
      if (!mounted) return;
      _policy.configureMemory(switch (info) {
        AndroidDeviceInfo() => info.physicalRamSize,
        IosDeviceInfo() => info.physicalRamSize,
        WindowsDeviceInfo() => info.systemMemoryInMegabytes,
        MacOsDeviceInfo() => info.memorySize ~/ (1024 * 1024),
        _ => 0,
      });
      // On Android device_info_plus reports ActivityManager.lowMemory here,
      // a pressure snapshot, not a permanent hardware classification.
      if (info is AndroidDeviceInfo && info.isLowRamDevice) {
        _policy.memoryPressure();
      }
      _publish();
    } on PlatformException catch (error) {
      Logs.messages.log('NChat RAM unavailable: ${error.code}');
    } on MissingPluginException {
      Logs.messages.log('NChat RAM information unavailable on this platform');
    }
  }

  void _batteryChanged() {
    _policy.setLowBattery(isLowBattery);
    _publish();
  }

  @override
  void didHaveMemoryPressure() {
    _policy.memoryPressure();
    _publish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    setState(() => _foreground = foreground);
    _updateSampling();
  }

  void _publish() {
    NChatPerformance._tier.value = _manual ?? _policy.tier;
    _updateSampling();
  }

  void _updateSampling() {
    _updateVisibility(_foreground && _visible > 0);
    final enabled = _foreground && _visible > 0 &&
        _manual == null && _policy.canSample;
    if (_sampling == enabled) return;
    _sampling = enabled;
    if (enabled) {
      _visibleSince = _binding.currentSystemFrameTimeStamp.inMicroseconds;
      _binding.addTimingsCallback(_timings);
    } else {
      _binding.removeTimingsCallback(_timings);
      _policy.resetSamples();
    }
  }

  void _timings(List<FrameTiming> frames) {
    _policy.sample(
      frames,
      refreshRate: _view.display.refreshRate,
      visibleSince: _visibleSince,
    );
    NChatPerformance._tier.value = _policy.tier;
  }

  @override
  void dispose() {
    _updateVisibility(false);
    _binding.removeObserver(this);
    _modeChanges.removeListener(_readMode);
    BatteryMonitorService.instance.removeListener(_batteryChanged);
    if (_sampling) _binding.removeTimingsCallback(_timings);
    NChatPerformance._tier.value = NChatTier.balanced;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Runtime(
    owner: this,
    foreground: _foreground,
    child: _TierScope(child: widget.child),
  );
}

class _Runtime extends InheritedWidget {
  const _Runtime({
    required this.owner,
    required this.foreground,
    required super.child,
  });
  final _PerformanceState owner;
  final bool foreground;

  @override
  bool updateShouldNotify(_Runtime oldWidget) =>
      owner != oldWidget.owner || foreground != oldWidget.foreground;
}

/// Counts only visible NChat routes and tabs, never frames from other features.
class NChatPerformanceActivity extends StatefulWidget {
  const NChatPerformanceActivity({super.key, required this.child});
  final Widget child;

  @override
  State<NChatPerformanceActivity> createState() => _ActivityState();
}

class _ActivityState extends State<NChatPerformanceActivity> {
  _PerformanceState? _owner;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attach(TickerMode.valuesOf(context).enabled
        ? context.dependOnInheritedWidgetOfExactType<_Runtime>()?.owner
        : null);
  }

  void _attach(_PerformanceState? next) {
    final previous = _owner;
    if (previous == next) return;
    _owner = next;
    if (previous != null) {
      previous._visible--;
      previous._updateSampling();
    }
    if (next != null) {
      next._visible++;
      next._updateSampling();
    }
  }

  @override
  void dispose() {
    _attach(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ChatMarker(child: widget.child);
}

class _ChatMarker extends InheritedWidget {
  const _ChatMarker({required super.child});

  @override
  bool updateShouldNotify(_ChatMarker oldWidget) => false;
}
