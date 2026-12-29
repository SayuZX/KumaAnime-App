import 'dart:collection';

import '../content.dart';

const peopleFields = ['character', 'actor', 'studio', 'author', 'artist'];

List<String> facetValues(ContentItem item, String field) => switch (field) {
  'collection' => item.strings('collections'),
  'character' => item.characters,
  'actor' => item.cast,
  'studio' => item.studios,
  'author' => item.authors,
  'artist' => item.artists,
  'genre' => item.genres,
  'country' ||
  'language' ||
  'format' => [if (item.text(field).isNotEmpty) item.text(field)],
  _ => [
    item.title,
    if (item.originalTitle.isNotEmpty) item.originalTitle,
    ...item.aliases,
  ],
};

({String query, ContentData filters}) searchInput(
  String input,
  String field,
  ContentData filters,
) {
  final query = input.trim();
  if (query.isEmpty) return (query: '', filters: filters);
  if (peopleFields.contains(field))
    return (query: '', filters: {...filters, field: query});
  final year = RegExp(r'^(?:(.+)\s+)?((?:18|19|20|21)\d{2})$')
      .firstMatch(query);
  if (year != null && !filters.containsKey('year'))
    return (
      query: year[1] ?? '',
      filters: {...filters, 'year': int.parse(year[2]!)},
    );
  return (query: query, filters: filters);
}

final _punctuation = RegExp(r'[^\p{L}\p{N}]', unicode: true);
String _key(String text) => text.toLowerCase().replaceAll(_punctuation, '');

// Per-screen index of suggestions, not a persistent mirror of provider records.
class SuggestionIndex {
  final _entries = LinkedHashMap<String, Map<String, Map<String, String>>>();
  void add(Iterable<ContentItem> items) {
    for (final item in items) {
      _entries.remove(item.id);
      _entries[item.id] = {
        for (final field in ['', ...peopleFields])
          field: {
            for (final value in facetValues(item, field).take(30))
              _key(value): value,
          },
      };
      if (_entries.length > 180) _entries.remove(_entries.keys.first);
    }
  }

  List<String> suggest(String input, String field, {int limit = 6}) {
    final key = _key(input);
    final exact = <String, String>{},
        partial = <String, String>{},
        near = <String, String>{};
    for (final row in _entries.values) {
      for (final entry in row[field]!.entries) {
        final term = entry.key;
        if (term.isEmpty) continue;
        if (term.startsWith(key))
          exact[term] = entry.value;
        else if (term.contains(key))
          partial[term] = entry.value;
        else if (key.length >= 4 && _oneEdit(term, key))
          near[term] = entry.value;
        if (exact.length >= limit) return exact.values.toList();
      }
    }
    return [
      ...exact.values,
      ...partial.values,
      ...near.values,
    ].take(limit).toList();
  }
}

bool _oneEdit(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  if (i == a.length || i == b.length) return true;
  if (a.length == b.length &&
      i + 1 < a.length &&
      a[i] == b[i + 1] &&
      b[i] == a[i + 1] &&
      a.substring(i + 2) == b.substring(i + 2))
    return true;
  return a.substring(i + (a.length >= b.length ? 1 : 0)) ==
      b.substring(i + (b.length >= a.length ? 1 : 0));
}

List<String> recentSearches(List<String> history, String value) => [
  value.trim(),
  ...history
      .where((term) => term.toLowerCase() != value.trim().toLowerCase())
      .take(11),
];

num unitOrdinal(ContentUnit unit) =>
    unit.data['number'] is num ? unit.data['number'] as num : unit.number;

bool dayOnly(ContentUnit unit) =>
    unit.data['dateOnly'] == true ||
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(unit.text('release'));

List<ContentUnit> selectUnits(
  List<ContentUnit> units, {
  String search = '',
  int? season,
  bool descending = false,
}) {
  final needle = search.trim().toLowerCase();
  final matches = units.where(
    (unit) =>
        (season == null || unit.seasonOrder == season) &&
        (needle.isEmpty ||
            unit.title.toLowerCase().contains(needle) ||
            unitOrdinal(unit).toString() == needle),
  );
  final rows = matches.toList();
  if (rows.every((e) => unitOrdinal(e) > 0)) {
    rows.sort((a, b) {
      final seasons = a.seasonOrder.compareTo(b.seasonOrder);
      return seasons != 0 ? seasons : unitOrdinal(a).compareTo(unitOrdinal(b));
    });
  }
  return descending ? rows.reversed.toList() : rows;
}

bool playableUnit(ContentItem item, ContentUnit unit) {
  if (unit.release?.isAfter(DateTime.now()) == true) return false;
  if (unit.pages.isNotEmpty || unit.sources.isNotEmpty) return true;
  if (unit.data['resolvable'] == false || unit.data['playable'] == false)
    return false;
  return unit.data['resolvable'] == true ||
      unit.data['playable'] == true ||
      item.data['playable'] == true ||
      item.data['resolvable'] == true;
}

ContentUnit? resumeUnit(
  ContentItem item,
  List<ContentUnit> rows,
  String last,
  bool Function(String) completed,
) {
  final first = rows.indexWhere((e) => e.id == last);
  if (first >= 0) {
    for (var i = first; i < rows.length; i++) {
      if (!completed(rows[i].id) && playableUnit(item, rows[i])) return rows[i];
    }
  }
  return rows.where((e) => playableUnit(item, e)).firstOrNull;
}

ContentUnit? upcoming(ContentItem item) {
  final raw = item.data['nextEpisode'] ?? item.data['scheduledEpisode'];
  if (raw is Map<String, dynamic>) return ContentUnit.fromMap(raw);
  return item.units
      .where((e) => e.release?.isAfter(DateTime.now()) == true)
      .firstOrNull;
}
