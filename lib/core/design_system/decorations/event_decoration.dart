import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/core/update/storage/resource_manager.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

enum NovaBannerPlacement { homePromotion, homeEvent, homeContent }

@immutable
class NovaEventDecoration {
  const NovaEventDecoration({
    required this.id,
    required this.startsAt,
    required this.endsAt,
    this.artwork,
    this.color,
    this.priority = 0,
    this.banners = const {
      NovaBannerPlacement.homePromotion,
      NovaBannerPlacement.homeEvent,
      NovaBannerPlacement.homeContent,
    },
  });
  final String id;
  final DateTime startsAt, endsAt;
  final Uri? artwork;
  final Color? color;
  final int priority;
  final Set<NovaBannerPlacement> banners;

  bool activeAt(DateTime now) =>
      !now.isBefore(startsAt) && now.isBefore(endsAt);

  static const schemaVersion = 1;
  static const nova2027 = 'nova_2027';
  static List<NovaEventDecoration> _bundled = const [];
  static Future<void>? _calendar;

  static Future<void> loadCalendar() => _calendar ??= _loadCalendar();

  static Future<void> _loadCalendar() async {
    try {
      final raw = await rootBundle.loadString('assets/seasonal/events.json');
      _bundled = parse(raw, localDates: true);
    } catch (error, stack) {
      _calendar = null;
      FlutterError.reportError(FlutterErrorDetails(
        exception: error, stack: stack, library: 'Nova seasonal calendar',
      ));
    }
  }

  bool get bannerOnly => id == nova2027;

  static NovaEventDecoration? resolve(
    List<NovaEventDecoration> events,
    DateTime now,
  ) => events.where((event) => event.activeAt(now)).firstOrNull;

  static List<NovaEventDecoration> schedule(
    String json, {
    bool enabled = true,
    String? installed,
  }) {
    if (!enabled) return const [];
    final raw = json.trim() == '[]' ? installed ?? json : json;
    return raw.trim() == '[]' ? _bundled : parse(raw);
  }

  static List<NovaEventDecoration> parse(String json, {bool localDates = false}) {
    final Object? raw;
    try {
      raw = jsonDecode(json);
    } on FormatException {
      return const [];
    }
    final rows = switch (raw) {
      {'v': schemaVersion, 'events': final List events} => events,
      final List events => events,
      _ => const [],
    };
    final ids = <String>{};
    final events = <NovaEventDecoration>[];
    for (final entry in rows.take(64)) {
      if (entry is! Map || entry['enabled'] == false) continue;
      final id = entry['id'];
      if (const {'christmas', 'combined', 'new_year'}.contains(id)) continue;
      if (id is! String || !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(id))
        continue;
      final start = DateTime.tryParse('${entry['startsAt']}');
      final end = DateTime.tryParse('${entry['endsAt']}');
      if (start == null ||
          end == null ||
          (!localDates && (!start.isUtc || !end.isUtc)) ||
          !start.isBefore(end) ||
          !ids.add(id))
        continue;
      final targets = entry['banners'];
      final banners = NovaBannerPlacement.values
          .where((value) => targets == null || targets is List && targets.contains(value.name))
          .toSet();
      if (banners.isEmpty) continue;
      final color = entry['color'];
      final uri = Uri.tryParse('${entry['artwork']}');
      events.add(
        NovaEventDecoration(
          id: id,
          startsAt: start,
          endsAt: end,
          priority: entry['priority'] is int ? entry['priority'] : 0,
          banners: Set.unmodifiable(banners),
          color: color is String && RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(color)
              ? Color(0xff000000 | int.parse(color.substring(1), radix: 16))
              : null,
          artwork:
              uri != null &&
                  uri.scheme == 'https' &&
                  uri.host.isNotEmpty &&
                  uri.userInfo.isEmpty
              ? uri
              : null,
        ),
      );
    }
    events.sort((a, b) {
      final byPriority = b.priority.compareTo(a.priority);
      return byPriority != 0 ? byPriority : a.id.compareTo(b.id);
    });
    return List.unmodifiable(events);
  }
}

extension NovaEventContext on BuildContext {
  NovaEventDecoration? get eventDecoration =>
      dependOnInheritedWidgetOfExactType<_EventTheme>()?.active;
  bool get animateEvent =>
      (dependOnInheritedWidgetOfExactType<_EventMotion>()?.animate ?? true) &&
      NChatPerformance.effectsTier(this) != NChatTier.lite;
  DateTime get eventTime =>
      dependOnInheritedWidgetOfExactType<_EventTheme>()?.now() ??
      DateTime.now();
  List<NovaEventDecoration> get eventSchedule =>
      dependOnInheritedWidgetOfExactType<_EventTheme>()?.events ?? const [];
}

class _EventMotion extends InheritedWidget {
  const _EventMotion(this.animate, {required super.child});
  final bool animate;

  @override
  bool updateShouldNotify(_EventMotion old) => old.animate != animate;
}

class _EventTheme extends InheritedWidget {
  const _EventTheme(this.events, this.active, this.now, {required super.child});
  final DateTime Function() now;
  final List<NovaEventDecoration> events;
  final NovaEventDecoration? active;
  @override
  bool updateShouldNotify(_EventTheme old) =>
      old.events != events || old.active != active || old.now != now;
}

/// One schedule and timer for the entire app, never a timer per scrolling row.
class NovaEventScope extends StatefulWidget {
  const NovaEventScope({
    super.key,
    required this.child,
    this.now = DateTime.now,
  });
  final DateTime Function() now;
  final Widget child;
  @override
  State<NovaEventScope> createState() => _NovaEventScopeState();
}

class _NovaEventScopeState extends State<NovaEventScope>
    with WidgetsBindingObserver {
  final settings = NChatSettings.instance;
  final remote = RemoteFlags.instance;
  late final _preferences = Listenable.merge([
    for (final key in const [
      'disableSeasonal',
      'disableDecorations',
      'dataSaver',
      'disableAnimations',
      'motionPercent',
    ])
      settings.changes(key),
  ]);
  Timer? _timer;
  List<NovaEventDecoration> _events = const [];
  NovaEventDecoration? _active;
  (String, String?, bool)? _source;
  ResourceManager? _packs;
  String? _scheduleOverride;
  bool _visible = true;
  bool _animate = true;
  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _visible =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
    remote.revision.addListener(_load);
    _preferences.addListener(_schedule);
    ResourceScope.current.addListener(_bindResources);
    _bindResources();
    _load();
    unawaited(NovaEventDecoration.loadCalendar().then((_) {
      if (!mounted) return;
      _source = null;
      _load();
    }));
  }

  void _bindResources() {
    _packs?.removeListener(_readSchedule);
    _packs = ResourceScope.current.value;
    _packs?.addListener(_readSchedule);
    unawaited(_readSchedule());
  }

  Future<void> _readSchedule() async {
    final file = _packs?.file('themes', 'events.json');
    String? value;
    if (file != null) {
      try {
        if (await file.length() <= 128 << 10) {
          final bytes = await _packs?.tryRead('themes', 'events.json');
          if (bytes != null) value = utf8.decode(bytes);
        }
      } on Exception catch (error) {
        debugPrint('Invalid seasonal schedule: ${error.runtimeType}');
      }
    }
    if (!mounted || file?.path != _packs?.file('themes', 'events.json')?.path)
      return;
    _scheduleOverride = value;
    _load();
  }

  void _load() {
    final raw = remote.cardEvents;
    final enabled = remote.getBool(RemoteFlagKeys.seasonalEnabled);
    final source = (raw, _scheduleOverride, enabled);
    if (_source == source) return;
    _source = source;
    _events = NovaEventDecoration.schedule(
      raw,
      enabled: enabled,
      installed: _scheduleOverride,
    );
    _schedule(refresh: true);
  }

  void _schedule({bool refresh = false}) {
    if (!_visible) return;
    _timer?.cancel();
    final now = widget.now();
    final disabled =
        settings.flag('disableSeasonal') ||
        settings.flag('disableDecorations') ||
        settings.flag('dataSaver');
    final animate =
        !settings.flag('disableAnimations') &&
        settings.number('motionPercent') > 0;
    final active = disabled ? null : NovaEventDecoration.resolve(_events, now);
    DateTime? next;
    for (final event in _events) {
      final boundary = now.isBefore(event.startsAt)
          ? event.startsAt
          : event.endsAt;
      if (boundary.isAfter(now) && (next == null || boundary.isBefore(next))) {
        next = boundary;
      }
    }
    if (next != null) _timer = Timer(next.difference(now), _schedule);
    if (refresh || active != _active || animate != _animate) {
      setState(() {
        _active = active;
        _animate = animate;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_visible == resumed) return;
    _visible = resumed;
    if (resumed) {
      _schedule(refresh: true);
    } else {
      _timer?.cancel();
      setState(() => _animate = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    remote.revision.removeListener(_load);
    ResourceScope.current.removeListener(_bindResources);
    _packs?.removeListener(_readSchedule);
    _preferences.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _EventTheme(
    _events,
    _active,
    widget.now,
    child: _EventMotion(_visible && _animate, child: widget.child),
  );
}
