import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/features/badges/controllers/badge_controller.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/seasonal/repositories/seasonal_repository.dart';
import 'package:kumaanime/features/seasonal/services/seasonal_event_service.dart';
import 'package:kumaanime/features/seasonal/services/seasonal_scheduler.dart';

/// Mounted once above the navigator. Artwork switches must not disable grants.
class NovaEventScope extends StatefulWidget {
  const NovaEventScope({
    super.key,
    required this.child,
    this.now,
    this.controller,
    this.repository = const SeasonalRepository(),
  });

  final Widget child;
  final DateTime Function()? now;
  final BadgeController? controller;
  final SeasonalRepository repository;

  @override
  State<NovaEventScope> createState() => _NovaEventScopeState();
}

class _NovaEventScopeState extends State<NovaEventScope>
    with WidgetsBindingObserver {
  final settings = NChatSettings.instance;
  final remote = RemoteFlags.instance;
  late final _badges = widget.controller ?? BadgeController.instance;
  late final _events = SeasonalEventService(widget.repository);
  late final _scheduler = SeasonalScheduler(
    now: () =>
        widget.now?.call() ??
        DateTime.fromMillisecondsSinceEpoch(_badges.now, isUtc: true),
    onDay: _badges.calendarChanged,
  );
  late final _preferences = Listenable.merge([
    for (final key in const [
      'disableSeasonal',
      'disableDecorations',
      'dataSaver',
      'disableAnimations',
      'motionPercent',
    ])
      settings.changes(key),
    remote.revision,
    _events,
    _badges.clockRevision,
  ]);
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _visible =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
    _preferences.addListener(_update);
    _update();
    unawaited(_events.start());
  }

  void _update() => _scheduler.update(
    calendar: _events.value,
    visible: _visible,
    enabled:
        remote.getBool(RemoteFlagKeys.seasonalEnabled) &&
        !settings.flag('disableSeasonal') &&
        !settings.flag('disableDecorations') &&
        !settings.flag('dataSaver'),
    motion:
        !settings.flag('disableAnimations') &&
        settings.number('motionPercent') > 0,
  );

  @override
  void didUpdateWidget(NovaEventScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.now != oldWidget.now) _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_visible == resumed) return;
    _visible = resumed;
    _update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preferences.removeListener(_update);
    _scheduler.dispose();
    _events.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _scheduler.bind(widget.child);
}
