import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';

typedef Airing = ({
  int id,
  String title,
  String cover,
  double? rating,
  int episode,
  String time,
});

typedef _Week = List<List<Airing>>;

enum ScheduleStatus { loading, available, offline, error }

class JadwalSchedule extends ChangeNotifier {
  JadwalSchedule({required this.isOnline, required this.anilist});

  final Future<bool> Function() isOnline;
  final Anilist anilist;
  static const _cacheKey = 'jadwal_cache';
  static const dayCount = DateTime.daysPerWeek;
  _Week _week = const [];
  ScheduleStatus _status = ScheduleStatus.loading;
  bool _disposed = false;
  Future<void>? _pending;

  ScheduleStatus get status => _status;
  bool get hasData => _week.any((day) => day.isNotEmpty);
  List<Airing> day(int index) => _week[index];

  Future<void> refresh({bool fromCache = false}) => _pending ??=
      _load(fromCache).whenComplete(() => _pending = null);

  Future<void> _load(bool fromCache) async {
    if (_status != ScheduleStatus.loading) {
      _status = ScheduleStatus.loading;
      notifyListeners();
    }
    if (fromCache) {
      _week = await _readCache();
      if (_disposed) return;
    }
    final online = await isOnline();
    if (_disposed) return;
    if (!online) {
      _status = ScheduleStatus.offline;
      notifyListeners();
      return;
    }
    try {
      _week = await _fetch(DateTime.now());
      _status = ScheduleStatus.available;
      _writeCache(_week);
    } catch (error) {
      if (kDebugMode) debugPrint('[DEBUG] Error fetching schedule: $error');
      _status = hasData ? ScheduleStatus.available : ScheduleStatus.error;
    }
    if (!_disposed) notifyListeners();
  }

  Future<_Week> _fetch(DateTime now) async {
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    final start = monday.millisecondsSinceEpoch ~/ 1000;
    final end = monday.add(const Duration(days: dayCount)).millisecondsSinceEpoch ~/ 1000;
    final query = '''
      query {
        Page(perPage: 100) {
          airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
            episode
            airingAt
            media {
              id
              title { english romaji native }
              coverImage { large }
              averageScore
            }
          }
        }
      }
    ''';
    final response = await anilist.fetchQuery(query, null);
    if (response?['Page'] == null) throw Exception('Invalid schedule response');
    final List<dynamic> schedules = response['Page']['airingSchedules'] ?? const [];
    final week = List.generate(dayCount, (_) => <Airing>[]);
    for (final item in schedules) {
      final epoch = item['airingAt'] as int? ?? 0;
      final time = DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
      final media = item['media'] as Map<String, dynamic>? ?? const {};
      final title = media['title'] as Map<String, dynamic>? ?? const {};
      final score = media['averageScore'] as num?;
      week[time.weekday - 1].add((
        id: media['id'] as int? ?? 0,
        title: title['english'] ?? title['romaji'] ?? title['native'] ?? '',
        cover: media['coverImage']?['large'] ?? '',
        rating: score == null ? null : score / 10.0,
        episode: item['episode'] as int? ?? 1,
        time: '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
      ));
    }
    return week;
  }

  static Future<void> _writeCache(_Week week) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      await box.put(_cacheKey, jsonEncode(week, toEncodable: (value) {
        final item = value as Airing;
        return {
          'id': item.id,
          'title': item.title,
          'cover': item.cover,
          'rating': item.rating,
          'episode': item.episode,
          'time': item.time,
        };
      }));
    } catch (_) {
      // The schedule remains usable if persistence is unavailable.
    }
  }

  static Future<_Week> _readCache() async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      final String? raw = box.get(_cacheKey);
      if (raw == null || raw.isEmpty) return const [];
      final week = jsonDecode(raw) as List;
      if (week.length != dayCount) return const [];
      return [
        for (final day in week)
          [
            for (final item in day as List)
              (
                id: item['id'] as int,
                title: item['title'] as String,
                cover: item['cover'] as String,
                rating: (item['rating'] as num?)?.toDouble(),
                episode: item['episode'] as int,
                time: item['time'] as String,
              ),
          ],
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
