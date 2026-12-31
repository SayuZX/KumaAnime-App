import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/core/update/storage/resource_manager.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

@immutable
class NovaEventDecoration {
  const NovaEventDecoration({
    required this.id,
    required this.startsAt,
    required this.endsAt,
    this.artwork,
    this.color,
    this.priority = 0,
  });
  final String id;
  final DateTime startsAt, endsAt;
  final Uri? artwork;
  final Color? color;
  final int priority;

  bool activeAt(DateTime now) =>
      !now.isBefore(startsAt) && now.isBefore(endsAt);

  static const schemaVersion = 1;
  static final festive = Map<String, NovaEventDecoration>.unmodifiable({
    for (final (id, start, end) in [
      ('christmas', DateTime(2026, 12, 15), DateTime(2026, 12, 26)),
      ('combined', DateTime(2026, 12, 26), DateTime(2026, 12, 31)),
      ('new_year', DateTime(2026, 12, 31), DateTime(2027, 1, 8)),
    ])
      id: NovaEventDecoration(id: id, startsAt: start, endsAt: end),
  });

  static NovaEventDecoration? resolve(
    List<NovaEventDecoration> events,
    DateTime now, {
    String mode = 'auto',
  }) =>
      festive[mode] ?? events.where((event) => event.activeAt(now)).firstOrNull;

  static List<NovaEventDecoration> schedule(String json) =>
      json.trim() == '[]' ? List.unmodifiable(festive.values) : parse(json);

  static List<NovaEventDecoration> parse(String json) {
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
      if (id is! String || !RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(id))
        continue;
      final start = DateTime.tryParse('${entry['startsAt']}');
      final end = DateTime.tryParse('${entry['endsAt']}');
      if (start == null ||
          end == null ||
          !start.isUtc ||
          !end.isUtc ||
          !start.isBefore(end) ||
          !ids.add(id))
        continue;
      final color = entry['color'];
      final uri = Uri.tryParse('${entry['artwork']}');
      events.add(
        NovaEventDecoration(
          id: id,
          startsAt: start,
          endsAt: end,
          priority: entry['priority'] is int ? entry['priority'] : 0,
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
      dependOnInheritedWidgetOfExactType<_EventTheme>()?.animate ?? true;
  DateTime get eventTime =>
      dependOnInheritedWidgetOfExactType<_EventTheme>()?.now() ??
      DateTime.now();
  List<NovaEventDecoration> get eventSchedule =>
      dependOnInheritedWidgetOfExactType<_EventTheme>()?.events ?? const [];
}

class _EventTheme extends InheritedWidget {
  const _EventTheme(
    this.events,
    this.active,
    this.animate,
    this.now, {
    required super.child,
  });
  final DateTime Function() now;
  final bool animate;
  final List<NovaEventDecoration> events;
  final NovaEventDecoration? active;
  @override
  bool updateShouldNotify(_EventTheme old) =>
      old.events != events ||
      old.active != active ||
      old.animate != animate ||
      old.now != now;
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
  String? _raw;
  ResourceManager? _packs;
  String? _scheduleOverride;
  bool _visible = true;
  bool _animate = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    remote.revision.addListener(_load);
    _preferences.addListener(_schedule);
    ResourceScope.current.addListener(_bindResources);
    _bindResources();
    _load();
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
    if (!mounted || file?.path != _packs?.file('themes', 'events.json')?.path) return;
    _scheduleOverride = value;
    _load();
  }

  void _load() {
    final raw = _scheduleOverride ?? remote.cardEvents;
    if (_raw == raw) return;
    _raw = raw;
    _events = NovaEventDecoration.schedule(raw);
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
    final active = disabled
        ? null
        : NovaEventDecoration.resolve(
            _events,
            now,
            mode: settings.text('seasonalMode'),
          );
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
    _visible = state == AppLifecycleState.resumed;
    if (_visible) {
      _schedule(refresh: true);
    } else {
      _timer?.cancel();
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
  Widget build(BuildContext context) =>
      _EventTheme(_events, _active, _animate, widget.now, child: widget.child);
}
