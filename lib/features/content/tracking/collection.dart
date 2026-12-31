import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:kumaanime/features/content/content.dart';

enum WatchStatus {
  watching,
  completed,
  planToWatch,
  paused,
  dropped,
  rewatching,
}

enum ReadStatus { reading, completed, planToRead, paused, dropped, rereading }

String trackingDigest(String value) =>
    sha256.convert(utf8.encode(value)).toString();

final _invalidText = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\u202a-\u202e]');

List<String> _tags(List<String> values) => values
    .where(
      (tag) =>
          tag.trim().isNotEmpty &&
          tag.length <= 80 &&
          !_invalidText.hasMatch(tag),
    )
    .take(24)
    .toList(growable: false);

/// A library entry is not a source grant. Never persist resolved media or
/// temporary download URLs, pages, credentials, or provider-specific payloads.
ContentData librarySnapshot(ContentItem item) => {
  'id': item.id,
  'kind': item.kind.name,
  if (item.kind == ContentKind.series &&
      item.strings('collections').contains('asian-drama'))
    'collections': const ['asian-drama'],
  'title': item.title,
  'poster': item.poster.startsWith('https://') && item.poster.length <= 2048
      ? item.poster
      : '',
  'genres': _tags(item.genres),
  'authors': _tags(item.authors),
  'studios': _tags(item.studios),
  'chapterCount': item.chapterCount.clamp(0, 100000),
  'episodeCount': item.episodeCount.clamp(0, 100000),
  'status': item.status.length <= 80 && !_invalidText.hasMatch(item.status)
      ? item.status
      : '',
  'year': item.year.clamp(0, 9999),
};

int _time(ContentData? row, String key) => row?['times']?[key] as int? ?? 0;
int _at(ContentData row) => row['metaAt'] as int? ?? 0;

String _rowKey(String? id, [String? unitId]) => id == null
    ? 'prefs'
    : unitId == null
    ? 'i${trackingDigest(id)}'
    : 'u${trackingDigest(jsonEncode([id, unitId]))}';

class TrackingCollection {
  ContentData prefs = {'type': 'prefs', 'times': <String, dynamic>{}};
  final items = <String, ContentData>{};
  final _units = <(String, String), ContentData>{};
  final _models = <String, ContentItem>{};
  final _pending = <String, ContentData>{};
  int after = 0;
  int _clock = 0;
  bool? _extendedProgress;

  bool get enabled => prefs['enabled'] == true;
  bool get personalized => prefs['personalized'] == true;
  bool get share => prefs['share'] == true;
  bool get pending => _pending.isNotEmpty;
  bool get canSend => _extendedProgress != false
      ? pending
      : _pending.values.any((change) => change['key'] != 'bookmark');
  List<String> get genres => _time(prefs, 'genres') > _reset
      ? (prefs['genres'] as List?)?.cast<String>() ?? const []
      : const [];
  ContentData? unit(String id, String unitId) => _units[(id, unitId)];
  String lastUnit(String id) => items[id]?['last'] as String? ?? '';
  bool hidden(String id) => items[id]?['hidden'] == true;
  int get _reset => _time(prefs, 'reset');
  bool rejected(String id) =>
      items[id]?['rejected'] == true && _time(items[id], 'rejected') > _reset;
  String status(String id) => items[id]?['status'] as String? ?? '';
  bool listed(String id) => items[id]?['listed'] == true;
  bool favorite(String id) => items[id]?['favorite'] == true;
  bool following(String id) => items[id]?['following'] == true;
  int rating(String id) => items[id]?['rating'] as int? ?? 0;
  ContentItem _model(String id) =>
      _models[id] ??= ContentItem.fromMap(items[id]!['item'] as ContentData);
  List<ContentItem> get library =>
      _select((_) => true, _at, includeHidden: true);
  List<ContentItem> get recent => enabled
      ? _select((row) => row['viewed'] == true, (row) => _time(row, 'viewed'))
      : const [];
  List<ContentItem> get history => enabled
      ? _select((row) => row['last'] != null, (row) => _time(row, 'last'))
      : const [];
  List<ContentItem> get because => personalized && enabled
      ? _select(
          (row) =>
              _time(row, 'last') > _reset &&
              !rejected(row['id']) &&
              row['status'] != 'dropped' &&
              (rating(row['id']) == 0 || rating(row['id']) >= 5),
          (row) => _time(row, 'last'),
        )
      : const [];

  List<ContentItem> _select(
    bool Function(ContentData) match,
    int Function(ContentData) time, {
    bool includeHidden = false,
  }) {
    final rows =
        items.values
            .where((r) => (includeHidden || r['hidden'] != true) && match(r))
            .toList()
          ..sort((a, b) => time(b).compareTo(time(a)));
    return [for (final row in rows) _model(row['id'])];
  }

  List<ContentItem> get continuing => !enabled
      ? const []
      : _select((row) {
          final id = row['id'] as String, last = lastUnit(id);
          if (last.isEmpty ||
              const ['completed', 'dropped', 'paused'].contains(row['status']))
            return false;
          final progress = unit(id, last);
          if (progress == null) return false;
          if (progress['complete'] != true) return progress['position'] > 0;
          final item = _model(id);
          final count = item.readable ? item.chapterCount : item.episodeCount;
          return item.kind != ContentKind.movie &&
              (count == 0 || (row['finished'] ?? 0) < count);
        }, (row) => _time(row, 'last'));

  void restore(Iterable<String> records, int cursor) {
    after = cursor;
    for (final serialized in records) {
      final row = jsonDecode(serialized) as ContentData;
      if (row.containsKey('key')) {
        _clock = math.max(_clock, row['at'] as int);
        _pending[_changeKey(row)] = row;
      } else {
        _put(row);
      }
    }
    _sortPending();
  }

  void _put(ContentData row) {
    // Remote profile edits may be ahead of the device clock. A later local
    // edit must win both after a live merge and after restoring from disk.
    if (row['at'] case final int at) _clock = math.max(_clock, at);
    if (row['marksAt'] case final int at) _clock = math.max(_clock, at);
    if (row['times'] case final Map times) {
      for (final time in times.values.cast<int>()) {
        _clock = math.max(_clock, time);
      }
    }
    switch (row['type']) {
      case 'prefs':
        prefs = row;
      case 'item':
        items[row['id']] = row;
        _models.remove(row['id']);
      case 'unit':
        _units[(row['id'] as String, row['unitId'] as String)] = row;
    }
  }

  String _changeKey(ContentData change) {
    final key = change['key'];
    final id = change['item']?['id'] as String?;
    final unitId = key == 'progress' || key == 'bookmark'
        ? change['value']['unitId'] as String
        : null;
    final page = key == 'bookmark' ? ':${change['value']['page']}' : '';
    return 'q:$key:${_rowKey(id, unitId)}$page';
  }
  void _sortPending() {
    final queue = _pending.entries.toList()
      ..sort((a, b) => (a.value['at'] as int).compareTo(b.value['at']));
    _pending
      ..clear()
      ..addEntries(queue);
  }

  /// Values are written to Hive in a single batch. A null is an acknowledged
  /// queue slot, garbage-collected only after the cursor has committed.
  Map<String, dynamic> change(
    String key,
    Object value,
    int now, {
    ContentItem? item,
    required bool queue,
  }) {
    _clock = math.max(now, _clock + 1);
    final change = <String, dynamic>{
      'key': key,
      'value': key == 'genres' ? _tags(value as List<String>) : value,
      'at': _clock,
      if (item != null) 'item': librarySnapshot(item),
    };
    final writes = <String, dynamic>{};
    if (queue) {
      final slot = _changeKey(change);
      _pending.remove(slot);
      _pending[slot] = change;
      writes[slot] = jsonEncode(change);
    }
    if (key == 'reset') {
      final genreSlot = 'q:genres:prefs';
      if (_pending.remove(genreSlot) != null) writes[genreSlot] = null;
    }
    if (key == 'enabled' && value == false) {
      _pending.removeWhere((slot, pending) {
        if (!const ['viewed', 'progress'].contains(pending['key']))
          return false;
        writes[slot] = null;
        return true;
      });
    }
    _apply(change, writes);
    return writes;
  }

  void _apply(ContentData change, Map<String, dynamic> writes) {
    final key = change['key'] as String, at = change['at'] as int;
    final value = change['value'];
    final snapshot = change['item'] as ContentData?;
    final id = snapshot?['id'] as String?;
    if (key == 'bookmark') {
      final unitId = value['unitId'] as String;
      final chapter = unit(id!, unitId) ??
          <String, dynamic>{'type': 'unit', 'id': id, 'unitId': unitId};
      final page = value['page'].toString();
      final marks = chapter['marks'] as ContentData? ?? const {};
      if ((marks[page] as int? ?? 0).abs() >= at) return;
      chapter['marks'] = <String, dynamic>{
        ...marks,
        page: value['marked'] == true ? at : -at,
      };
      chapter['marksAt'] = math.max(chapter['marksAt'] as int? ?? 0, at);
      _put(chapter);
      writes[_rowKey(id, unitId)] = jsonEncode(chapter);
      return;
    }
    final row = id == null
        ? prefs
        : items.putIfAbsent(
            id,
            () => {'type': 'item', 'id': id, 'times': <String, dynamic>{}},
          );
    void assign(String field, dynamic v) {
      if (at <= _time(row, field)) return;
      row[field] = v;
      row['times'][field] = at;
    }

    if (id != null && at >= _at(row)) {
      if (snapshot?['kind'] == 'series' &&
          snapshot?['collections'] == null &&
          row['item']?['collections'] != null) {
        snapshot!['collections'] = row['item']['collections'];
      }
      row['item'] = snapshot;
      row['metaAt'] = at;
      _models.remove(id);
    }
    if (key == 'progress') {
      final unitId = value['unitId'] as String;
      final old = unit(id!, unitId);
      if (at > (old?['at'] ?? 0)) {
        final delta =
            (value['complete'] == true ? 1 : 0) -
            (old?['complete'] == true ? 1 : 0);
        row['finished'] = (row['finished'] ?? 0) + delta;
        assign('last', unitId);
        final unitRow = <String, dynamic>{
          'type': 'unit',
          'id': id,
          'marks': ?old?['marks'],
          'marksAt': ?old?['marksAt'],
          'at': at,
          ...(value as ContentData),
        };
        _put(unitRow);
        writes[_rowKey(id, unitId)] = jsonEncode(unitRow);
      }
    } else {
      assign(key, value);
      if (key == 'status' && value != '') assign('listed', true);
      if (key == 'listed' && value == false) assign('status', '');
      if (key == 'reset') assign('genres', <String>[]);
    }
    writes[_rowKey(id)] = jsonEncode(row);
  }

  List<ContentData> batch() {
    final changes = _extendedProgress == false
        ? _pending.values.where((change) => change['key'] != 'bookmark')
        : _pending.values;
    final batch = changes.take(4).toList(growable: false);
    // A cold start may have queued offline progress. Negotiate once before
    // sending a field that older servers reject with the entire batch.
    if (_extendedProgress == null && batch.any(_extended)) return const [];
    return batch;
  }

  static bool _extended(ContentData change) =>
      change['key'] == 'bookmark' ||
      change['item']?['collections'] != null ||
      change['key'] == 'progress' && change['value']['fraction'] != null;

  List<ContentData> payload(List<ContentData> batch) {
    if (_extendedProgress != false || !batch.any(_extended)) return batch;
    return [
      for (final change in batch)
        if (_extended(change))
          {
            ...change,
            if (change['item']?['collections'] != null)
              'item': Map<String, dynamic>.of(change['item'])..remove('collections'),
            if (change['key'] == 'progress' && change['value']['fraction'] != null)
              'value': Map<String, dynamic>.of(change['value'])..remove('fraction'),
          }
        else
          change,
    ];
  }

  Map<String, dynamic> merge(ContentData result, List<ContentData> sent) {
    _extendedProgress = result['extendedProgress'] == true;
    after = result['after'] as int;
    final writes = <String, dynamic>{'cursor': after};
    for (final change in sent) {
      final key = _changeKey(change);
      if (!identical(change, _pending[key])) continue;
      _pending.remove(key);
      writes[key] = null;
    }
    for (final row in (result['rows'] as List).cast<ContentData>()) {
      final id = row['id'] as String?, unitId = row['unitId'] as String?;
      final old = id == null
          ? prefs
          : unitId == null
          ? items[id]
          : unit(id, unitId);
      if (old?['updatedAt'] == row['updatedAt'] &&
          row['updatedAt'] != null &&
          sent.isEmpty)
        continue;
      // A page-only server echoes only its known fields. Retain the local
      // classification without restoring media or another device's offset.
      if (_extendedProgress == false &&
          row['item']?['kind'] == 'series' &&
          old?['item']?['collections'] != null) {
        row['item']['collections'] = old!['item']['collections'];
      }
      _put(row);
      writes[_rowKey(id, unitId)] = jsonEncode(row);
    }
    // Only replay changes touching an overwritten row, including changes made
    // during this request. Never acknowledge a newer seek with an older reply.
    for (final change in _pending.values) {
      final id = change['item']?['id'] as String?;
      if (writes.containsKey(_rowKey(id)) ||
          (change['key'] == 'progress' || change['key'] == 'bookmark') &&
              writes.containsKey(_rowKey(id, change['value']['unitId']))) {
        _apply(change, writes);
      }
    }
    return writes;
  }

  List<ContentItem> rank(List<ContentItem> candidates, {ContentItem? seed}) {
    final weights = <String, double>{};
    final reset = _reset;
    void add(Iterable<String> labels, double score) {
      for (final label in labels) {
        final key = label.toLowerCase();
        weights[key] = (weights[key] ?? 0) + score;
      }
    }

    Iterable<String> traits(ContentItem item) sync* {
      yield 'kind:${item.kind.name}';
      for (final author in item.authors) {
        yield 'author:$author';
      }
      for (final studio in item.studios) {
        yield 'studio:$studio';
      }
    }

    if (seed != null) {
      add(seed.genres, 4);
      add(traits(seed), 2);
    } else if (personalized) {
      add(genres, 8);
      for (final row in items.values) {
        final id = row['id'] as String;
        if (hidden(id)) continue;
        final item = _model(id);
        double score = 0;
        if (_time(row, 'favorite') > reset && favorite(id)) score += 5;
        if (_time(row, 'listed') > reset && listed(id)) score += 1;
        if (_time(row, 'following') > reset && following(id)) score += 3;
        if (_time(row, 'rating') > reset && rating(id) > 0)
          score += rating(id) - 5.5;
        if (_time(row, 'status') > reset) {
          score += switch (status(id)) {
            'completed' => 3,
            'dropped' => -4,
            _ => 0,
          };
        }
        if (enabled) {
          if (_time(row, 'viewed') > reset) score += .25;
          if (_time(row, 'last') > reset) {
            final current = unit(id, lastUnit(id));
            final total = current?['total'] as int? ?? 0;
            final fraction = total > 0
                ? (current?['position'] as int) / total
                : 0.0;
            final count = item.readable ? item.chapterCount : item.episodeCount;
            final completion =
                (row['finished'] as int? ?? 0) / math.max(1, count);
            score += fraction + 2 * completion.clamp(0, 1);
          }
        }
        if (rejected(id)) score = -6;
        if (score == 0) continue;
        add(item.genres, score);
        add(traits(item), score * .3);
      }
    }
    final ranked = <({ContentItem item, int index, double score})>[];
    for (final (index, item) in candidates.indexed) {
      if (hidden(item.id) ||
          rejected(item.id) ||
          item.id == seed?.id ||
          (personalized &&
              _time(items[item.id], 'status') > reset &&
              const ['completed', 'dropped'].contains(status(item.id))))
        continue;
      double score = 0;
      for (final tag in item.genres.followedBy(traits(item))) {
        score += weights[tag.toLowerCase()] ?? 0;
      }
      ranked.add((
        item: item,
        index: index,
        score: score / math.sqrt(math.max(1, item.genres.length)),
      ));
    }
    ranked.sort(
      (a, b) => a.score == b.score
          ? a.index.compareTo(b.index)
          : b.score.compareTo(a.score),
    );
    return [for (final entry in ranked) entry.item];
  }
}
