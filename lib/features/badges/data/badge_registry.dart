import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/features/seasonal/models/seasonal_calendar.dart';
import 'package:kumaanime/features/seasonal/services/badge_reward_service.dart';

import '../domain/badge_models.dart';

class BadgeRegistry extends ChangeNotifier {
  BadgeRegistry({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static final instance = BadgeRegistry();
  static const maxFeaturedBadges = 5;
  static const rankIds = [
    'nova_bronze', 'nova_silver', 'nova_gold', 'nova_platinum', 'nova_diamond',
    'nova_master', 'nova_grandmaster', 'nova_celestial', 'nova_legend', 'nova_god',
  ];
  static const _legacy = {
    'start': 'nova_first_light',
    'anime': 'nova_episode_explorer',
    'movie': 'nova_double_feature',
    'manga': 'nova_page_turner',
    'music': 'nova_on_repeat',
    'social': 'nova_break_the_ice',
    'community': 'nova_a_familiar_voice',
    'clan': 'nova_stronger_together',
    'world': 'nova_new_horizon',
    'event': 'nova_on_the_guest_list',
    'seasonal': 'nova_season_star',
    'hidden': 'nova_hidden_achievement',
  };
  static final _season = RegExp(r'^seasonal_[0-9]+$');
  static final _identifier = RegExp(r'^nova_[a-z0-9][a-z0-9_]{0,57}$');
  static final _cdn = RegExp(
    r'^https://(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/[a-zA-Z0-9._-]+)+\.webp$',
  );
  static const _groups = {
    'screen', 'music', 'nchat', 'achievements', 'world', 'achievement',
  };
  static const _folders = ['assets/nova_badges', 'assets/nova_badges_v2'];

  static String canonicalId(String id) {
    if (id.startsWith('nova_')) return id;
    if (id.startsWith('rank_') && id.length == 6) {
      final tier = id.codeUnitAt(5) - 48;
      if (tier >= 0 && tier < rankIds.length) return rankIds[tier];
    }
    if (_season.hasMatch(id)) return _legacy['seasonal']!;
    return _legacy[id] ?? id;
  }

  static bool validCdnAsset(String url) =>
      url.length <= 1024 &&
      _cdn.hasMatch(url) &&
      !url.contains('/../') &&
      !url.contains('/./');

  final AssetBundle _bundle;
  Future<void>? _loading;
  Map<String, BadgeEntry> _bundled = const {};
  Map<String, BadgeEntry> _entries = const {};
  Map<String, ({String en, String id})> _labels = const {};

  Map<String, BadgeEntry> _designs = const {};
  (SeasonalCalendar, String)? _day;

  bool get ready => _bundled.isNotEmpty;
  Iterable<BadgeEntry> get entries => _entries.values.followedBy(designs);
  Iterable<BadgeEntry> get designs => _designs.values;
  BadgeEntry? byId(String id) => _entries[canonicalId(id)] ?? _designs[id];

  void setCalendar(SeasonalCalendar calendar, String today) {
    if (_day == (calendar, today) || SeasonalCalendar.bundled.events.isEmpty) return;
    _day = (calendar, today);
    _designs = BadgeRewardService.catalog(calendar, today);
  }
  String? groupName(String group, String locale) =>
      locale.startsWith('id') ? _labels[group]?.id : _labels[group]?.en;

  Future<void> load() => _loading ??= _readCatalogs();

  Future<void> _readCatalogs() async {
    try {
      final (sources, calendar) = await (
        Future.wait([for (final folder in _folders) _bundle.loadString('$folder/catalog.json')]),
        SeasonalCalendar.load(),
      ).wait;
      final catalog = <String, BadgeEntry>{};
      final labels = <String, ({String en, String id})>{};
      for (var i = 0; i < sources.length; i++) {
        final source = jsonDecode(sources[i]) as Map;
        final badges = source['badges'] as List;
        final groups = <String, int>{};
        for (final Map group in source['groups'] as List) {
          final id = group['id'] as String;
          if (labels.containsKey(id)) throw _invalid;
          labels[id] = _label(group['name']);
          groups[id] = 0;
        }
        if (source['version'] != i + 1 || badges.length != (i == 0 ? 54 : 22)) {
          throw _invalid;
        }
        for (final row in badges) {
          final entry = _parseEntry(row);
          final id = entry.id;
          final group = entry.group;
          if (catalog.containsKey(id) ||
              !groups.containsKey(group) ||
              entry.asset != '${_folders[i]}/$id.webp' ||
              (i == 0 && !id.startsWith('nova_${group}_')) ||
              (group == 'rank' &&
                  (!rankIds.contains(id) || row['tier'] != rankIds.indexOf(id) + 1))) {
            throw _invalid;
          }
          groups[group] = groups[group]! + 1;
          catalog[id] = entry;
        }
        if (i == 0) {
          if (groups.length != 6 || groups.values.any((n) => n != 9)) {
            throw _invalid;
          }
        } else if (groups['rank'] != 10 || groups['achievement'] != 12 ||
            _legacy.values.any((id) => catalog[id]?.group != 'achievement')) {
          throw _invalid;
        }
      }
      if (_day == null) setCalendar(calendar, calendar.dateKey(DateTime.now()));
      _labels = labels;
      _entries = _bundled = Map.unmodifiable(catalog);
      notifyListeners();
    } on TypeError {
      _loading = null;
      throw _invalid;
    } on FlutterError {
      _loading = null;
      throw _invalid;
    } on Exception {
      _loading = null;
      rethrow;
    }
  }

  static const _invalid = FormatException('invalid_badge_catalog');
  static ({String en, String id}) _label(Object? value) {
    if (value case {'id': String id, 'en': String en}) {
      if (id.trim().isNotEmpty && en.trim().isNotEmpty &&
          id.length <= 80 && en.length <= 80) {
        return (id: id, en: en);
      }
    }
    throw _invalid;
  }

  static BadgeEntry _parseEntry(Map row) {
    final name = _label(row['name']);
    final id = row['id'] as String;
    if (!_identifier.hasMatch(id)) throw _invalid;
    return BadgeEntry(
      id: id,
      group: row['group'] as String,
      asset: row['asset'] as String,
      nameId: name.id,
      nameEn: name.en,
    );
  }

  // Stage the CDN manifest without publishing it until the whole response
  // (including viewer, inventory and equipment) has been validated.
  Map<String, BadgeEntry> withExtras(List extras) {
    if (!ready || extras.length > 64) throw _invalid;
    if (extras.isEmpty) return _bundled;
    final next = {..._bundled};
    final assets = <String>{};
    var changed = _entries.length != _bundled.length + extras.length;
    for (final row in extras) {
      final entry = _parseEntry(row);
      if (entry.id.startsWith(SeasonalOccasion.idPrefix) ||
          next.containsKey(entry.id) ||
          !_groups.contains(entry.group) ||
          !validCdnAsset(entry.asset) ||
          !assets.add(entry.asset)) {
        throw _invalid;
      }
      final old = _entries[entry.id];
      changed = changed || old == null || old.asset != entry.asset ||
          old.group != entry.group || old.nameId != entry.nameId ||
          old.nameEn != entry.nameEn;
      next[entry.id] = entry;
    }
    return changed ? Map.unmodifiable(next) : _entries;
  }

  void publish(Map<String, BadgeEntry> catalog) {
    if (identical(_entries, catalog)) return;
    _entries = catalog;
    notifyListeners();
  }

  void clearExtras() => publish(_bundled);
}
