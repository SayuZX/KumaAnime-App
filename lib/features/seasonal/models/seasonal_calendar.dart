import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum NovaZone {
  wib(7),
  wita(8),
  wit(9);

  const NovaZone(this.hours);
  final int hours;
  Duration get offset => Duration(hours: hours);

  DateTime local(DateTime instant) => instant.toUtc().add(offset);
  String dateKey(DateTime instant) =>
      local(instant).toIso8601String().substring(0, 10);

  Duration untilMidnight(DateTime instant) {
    final time = local(instant);
    return DateTime.utc(time.year, time.month, time.day + 1).difference(time);
  }
}

const _invalid = FormatException('invalid_seasonal_calendar');
final _datePattern = RegExp(r'^20(?:2[7-9]|[3-9]\d)-\d\d-\d\d$');
final _assetPattern = RegExp(r'^(0[1-9]|[1-9]\d|10\d|11[0-2])\.webp$');

@immutable
class SeasonalOccasion {
  const SeasonalOccasion._(
    this.date,
    this.title,
    this.titleEn,
    this.asset,
    this.id,
    this.holiday,
  );

  static const idPrefix = 'nova_day_';
  final String date, title, titleEn, asset, id;
  final bool holiday;

  String name(String locale) => locale.startsWith('id') ? title : titleEn;

  static String _label(Object? value) {
    if (value is! String) throw _invalid;
    final label = value.trim();
    if (label.isEmpty || label.length > 120) throw _invalid;
    return label;
  }

  static bool validDate(String value) =>
      _datePattern.hasMatch(value) &&
      DateTime.tryParse('${value}T00:00:00Z')
              ?.toIso8601String()
              .substring(0, 10) ==
          value;

  factory SeasonalOccasion.fromRow(Map row) {
    final date = row['date'];
    final asset = row['asset'];
    final holiday = row['holiday'];
    if (date is! String ||
        !validDate(date) ||
        asset is! String ||
        holiday is! bool) {
      throw _invalid;
    }
    final number = _assetPattern.firstMatch(asset)?.group(1);
    if (number == null) throw _invalid;
    final title = _label(row['title']);
    return SeasonalOccasion._(
      date,
      title,
      row.containsKey('titleEn')
          ? _label(row['titleEn'])
          : SeasonalCalendar._english[title] ?? title,
      'assets/seasonal/badges/$asset',
      '$idPrefix$number',
      holiday,
    );
  }

  factory SeasonalOccasion.fromReceipt(Map row) {
    final id = row['id'];
    if (id is! String || !id.startsWith(idPrefix)) throw _invalid;
    return SeasonalOccasion.fromRow({
      ...row,
      'asset': '${id.substring(idPrefix.length)}.webp',
    });
  }
}

/// Dates are civil days in the configured Indonesian zone, never device-local
/// instants or annually repeating month/day pairs (notably for lunar holidays).
class SeasonalCalendar {
  SeasonalCalendar._(this.zone, this.events) {
    for (final event in events) {
      (_byDay[event.date] ??= []).add(event);
      (_byDesign[event.id] ??= []).add(event);
    }
    _byDay.updateAll((_, v) => List.unmodifiable(v));
    _byDesign.updateAll((_, v) => List.unmodifiable(v));
  }

  final NovaZone zone;
  final List<SeasonalOccasion> events;
  final _byDay = <String, List<SeasonalOccasion>>{};
  final _byDesign = <String, List<SeasonalOccasion>>{};
  Iterable<String> get designs => _byDesign.keys;
  String dateKey(DateTime instant) => zone.dateKey(instant);
  List<SeasonalOccasion> on(DateTime instant) => onDate(dateKey(instant));
  List<SeasonalOccasion> onDate(String date) => _byDay[date] ?? const [];
  List<SeasonalOccasion> forBadge(String id) => _byDesign[id] ?? const [];

  static Map<String, String> _english = const {};
  static SeasonalCalendar _bundled = SeasonalCalendar._(NovaZone.wib, const []);
  static SeasonalCalendar get bundled => _bundled;
  static Future<SeasonalCalendar>? _loading;

  static Future<SeasonalCalendar> load() => _loading ??= _load();

  static Future<SeasonalCalendar> _load() async {
    final files = await Future.wait([
      rootBundle.loadString('assets/seasonal/calendar.json'),
      rootBundle.loadString('assets/seasonal/titles_en.json'),
    ]);
    _english = Map<String, String>.from(jsonDecode(files.last) as Map);
    return _bundled = SeasonalCalendar.fromJson(files.first);
  }

  factory SeasonalCalendar.fromJson(
    String json, {
    NovaZone zone = NovaZone.wib,
  }) => SeasonalCalendar._indexed(zone, _parseYear(jsonDecode(json)));

  static List<SeasonalOccasion> _parseYear(Object? rows, {String? year}) {
    if (rows is! List || rows.length > 512) throw _invalid;
    final seen = <(String, String)>{};
    final list = <SeasonalOccasion>[];
    for (final row in rows) {
      if (row is! Map) throw _invalid;
      final event = SeasonalOccasion.fromRow(row);
      if ((year != null && !event.date.startsWith('$year-')) ||
          !seen.add((event.date, event.id))) {
        throw _invalid;
      }
      list.add(event);
    }
    return list;
  }

  factory SeasonalCalendar._indexed(
    NovaZone zone,
    List<SeasonalOccasion> rows,
  ) {
    // The ZIP's source order breaks ties between holidays of equal priority.
    final ordered = rows.indexed.toList()
      ..sort((a, b) {
        final byDate = a.$2.date.compareTo(b.$2.date);
        if (byDate != 0) return byDate;
        if (a.$2.holiday != b.$2.holiday) return a.$2.holiday ? -1 : 1;
        return a.$1.compareTo(b.$1);
      });
    return SeasonalCalendar._(
      zone,
      List.unmodifiable(ordered.map((row) => row.$2)),
    );
  }

  /// A revision replaces complete years atomically. An empty year explicitly
  /// disables its events. One malformed row invalidates the whole revision.
  SeasonalCalendar configured(Map? config) {
    if (config == null || config.isEmpty) return this;
    final zoneName = config.containsKey('zone') ? config['zone'] : 'WIB';
    final selected = NovaZone.values
        .where((z) => z.name.toUpperCase() == zoneName)
        .firstOrNull;
    final years = config.containsKey('calendars')
        ? config['calendars']
        : const {};
    if (selected == null || years is! Map || years.length > 8) return this;
    if (years.isEmpty && selected == zone) return this;
    final rows = [
      for (final e in events)
        if (!years.containsKey(e.date.substring(0, 4))) e,
    ];
    try {
      for (final entry in years.entries) {
        final year = entry.key;
        if (year is! String || !SeasonalOccasion.validDate('$year-01-01'))
          return this;
        rows.addAll(_parseYear(entry.value, year: year));
      }
      return SeasonalCalendar._indexed(selected, rows);
    } on FormatException {
      return this;
    }
  }
}
