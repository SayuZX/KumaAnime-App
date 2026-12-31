import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../models/seasonal_calendar.dart';

/// A single wake-up for midnight and (only while visible) rotation, shared by
/// all Home and Explore carousels. The navigation subtree never observes ticks.
class SeasonalScheduler {
  SeasonalScheduler({required this.now, required this.onDay}) {
    _current = _Rotation(_schedule);
  }

  static SeasonalScheduler? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SeasonalBinding>()?.scheduler;

  static const rotation = Duration(seconds: 10);
  final DateTime Function() now;
  final void Function(SeasonalCalendar, String) onDay;
  final _primary = ValueNotifier<SeasonalOccasion?>(null);
  final _animate = ValueNotifier(false);
  final _calendar = ValueNotifier<(SeasonalCalendar, String)>((
    SeasonalCalendar.bundled,
    '',
  ));
  late final _Rotation _current;
  ValueListenable<SeasonalOccasion?> get current => _current;
  ValueListenable<SeasonalOccasion?> get primary => _primary;
  ValueListenable<bool> get animate => _animate;
  ValueListenable<(SeasonalCalendar, String)> get day => _calendar;
  bool get visible => _visible;

  Timer? _timer;
  bool _visible = false, _enabled = true;
  int _index = 0;
  List<SeasonalOccasion> _active = const [];

  Widget bind(Widget child) => _SeasonalBinding(scheduler: this, child: child);

  void update({
    required SeasonalCalendar calendar,
    required bool visible,
    required bool enabled,
    required bool motion,
  }) {
    _visible = visible;
    _enabled = enabled;
    _animate.value = visible && motion;
    if (!visible) {
      _timer?.cancel();
      return;
    }
    _sync(calendar);
  }

  void _sync(SeasonalCalendar calendar, {bool rotate = false}) {
    final instant = now();
    final day = calendar.dateKey(instant);
    final changed = _calendar.value != (calendar, day);
    if (changed) {
      _calendar.value = (calendar, day);
      onDay(calendar, day);
    }
    final items = _enabled ? calendar.onDate(day) : const <SeasonalOccasion>[];
    if (!identical(items, _active)) {
      _active = items;
      _index = 0;
    } else if (rotate && items.length > 1) {
      _index = (_index + 1) % items.length;
    }
    _primary.value = items.firstOrNull;
    _current.value = items.isEmpty ? null : items[_index];
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!_visible) return;
    final calendar = _calendar.value.$1;
    final midnight = calendar.zone.untilMidnight(now());
    final rotate =
        _active.length > 1 &&
        _animate.value &&
        _current.watched &&
        rotation < midnight;
    _timer = Timer(
      rotate ? rotation : midnight,
      () => _sync(calendar, rotate: rotate),
    );
  }

  void dispose() {
    _visible = false;
    _timer?.cancel();
    _current.dispose();
    _primary.dispose();
    _animate.dispose();
    _calendar.dispose();
  }
}

class _Rotation extends ValueNotifier<SeasonalOccasion?> {
  _Rotation(this.onDemand) : super(null);
  final VoidCallback onDemand;
  bool get watched => hasListeners;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) onDemand();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) onDemand();
  }
}

class _SeasonalBinding extends InheritedWidget {
  const _SeasonalBinding({required this.scheduler, required super.child});
  final SeasonalScheduler scheduler;

  @override
  bool updateShouldNotify(_SeasonalBinding oldWidget) =>
      oldWidget.scheduler != scheduler;
}
