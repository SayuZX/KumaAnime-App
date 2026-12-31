import 'dart:async';
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/data/hive.dart';

import '../content.dart';
import '../tracking/tracking.dart';
import 'catalog.dart';

class CatalogSearch extends ChangeNotifier {
  CatalogSearch(
    this.repository, {
    required this.kind,
    required this.sort,
    required this.filters,
  });
  final ContentRepository repository;
  String kind, sort;
  ContentData filters;
  final index = SuggestionIndex();
  final _results = <String, ContentItem>{};
  final _external = <String, String>{};
  List<ContentItem> items = const [];
  final unavailable = <String>{};
  List<String> trending = const [];
  bool stale = false, loading = false, more = false;
  String? error;
  int _page = 0;
  Timer? _debounce;
  Completer<void>? _request;
  Completer<void>? _keywords;
  String input = '';
  String get field => peopleFields.contains(kind) ? kind : '';
  String get category => field.isEmpty ? kind : 'all';
  bool get reading => kind == 'indonesian' ||
      ContentKind.values.any((e) => e.readable && e.name == kind);
  bool get browsing => field.isEmpty && input.isEmpty && filters.isEmpty;
  bool _disposed = false;
  bool get waiting => _debounce?.isActive == true;

  Future<void> reset(
    String value, {
    bool debounce = false,
    bool refresh = false,
  }) async {
    input = value.trim();
    _debounce?.cancel();
    _request?.complete();
    _request = null;
    _results.clear();
    _external.clear();
    if (input.isNotEmpty) {
      _keywords?.complete();
      _keywords = null;
    }
    items = const [];
    unavailable.clear();
    _page = 0;
    _targetPage = 1;
    error = null;
    stale = false;
    more = true;
    loading = false;
    if (debounce) {
      _debounce = Timer(const Duration(milliseconds: 320), () => load());
      notifyListeners();
    } else {
      await load(refresh: refresh);
    }
  }

  int _targetPage = 1;
  Future<void> calendarDay(DateTime day) async {
    final now = DateTime.now();
    _targetPage =
        DateTime.utc(
          day.year,
          day.month,
          day.day,
        ).difference(DateTime.utc(now.year, now.month, now.day)).inDays +
        1;
    if (_page < _targetPage) await load();
  }

  Future<void> load({bool refresh = false}) async {
    if (loading || !more || _disposed) return;
    if (input.runes.length > 120) {
      more = false;
      error = 'invalid_query';
      notifyListeners();
      return;
    }
    final signal = _request = Completer<void>();
    final request = searchInput(input, field, filters);
    loading = true;
    error = null;
    notifyListeners();
    try {
      final page = await repository.search(
        query: request.query,
        kind: category,
        sort: sort,
        page: _page + 1,
        filters: request.filters,
        abortTrigger: signal.future,
        refresh: refresh,
      );
      if (signal.isCompleted) return;
      _page++;
      more = page.more;
      stale = stale || page.stale;
      unavailable.addAll(page.unavailable);
      for (final item in page.items) {
        _merge(item);
      }
      index.add(page.items);
      items = _results.values.toList(growable: false);
      if (browsing && kind == 'all' && sort == 'trending') {
        _keywords?.complete();
        _keywords = null;
        trending = items.map((i) => i.title).take(8).toList();
      }
    } on ContentFailure catch (e) {
      if (!signal.isCompleted) error = e.code;
    } finally {
      if (!signal.isCompleted) {
        loading = false;
        _request = null;
        notifyListeners();
        if (sort == 'schedule' && error == null && more && _page < _targetPage)
          await load();
      }
    }
  }

  void _merge(ContentItem item) {
    final release = sort == 'schedule' ? upcoming(item)?.release : null;
    if (release != null) {
      _results['${item.id}/$release'] = item;
      return;
    }
    final ids = item.data['externalIds'];
    final aliases = <String>[];
    var key = item.id;
    if (ids is Map) {
      for (final entry in ids.entries) {
        if (entry.value == null || entry.value.toString().isEmpty) continue;
        final alias = '${item.kind.name}/${entry.key}/${entry.value}';
        final existing = _external[alias];
        if (existing != null) {
          final previous = _results[existing]!;
          if (previous.year > 0 &&
              item.year > 0 &&
              previous.year != item.year) {
            continue;
          }
          final before = previous.data['externalIds'];
          if (before is! Map) continue;
          if (!ids.entries.any(
            (e) =>
                before[e.key] != null &&
                e.value != null &&
                before[e.key].toString() != e.value.toString(),
          ))
            key = existing;
        }
        aliases.add(alias);
      }
    }
    for (final alias in aliases) {
      _external[alias] = key;
    }
    final previous = _results[key];
    if (previous == null) {
      _results[key] = item;
      return;
    }
    final providers = {
      for (final row in [
        ...previous.rows('providers'),
        ...item.rows('providers'),
      ])
        row['id']: row,
    };
    final before = previous.data['externalIds'];
    _results[key] = ContentItem.fromMap({
      ...previous.data,
      if (providers.isNotEmpty) 'providers': providers.values.toList(),
      if (ids is Map) 'externalIds': {...ids, if (before is Map) ...before},
    });
  }

  Future<void> keywords() async {
    if (_keywords != null || trending.isNotEmpty || _disposed) return;
    final signal = _keywords = Completer<void>();
    try {
      final result = await repository.search(
        sort: 'trending',
        abortTrigger: signal.future,
      );
      if (signal.isCompleted) return;
      index.add(result.items);
      trending = result.items.map((item) => item.title).take(8).toList();
      notifyListeners();
    } on ContentFailure {
      /* The search field remains usable during outages. */
    } finally {
      if (identical(signal, _keywords)) _keywords = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _request?.complete();
    _keywords?.complete();
    _debounce?.cancel();
    super.dispose();
  }
}

class SearchHistory extends ValueNotifier<List<String>> {
  SearchHistory(this.tracking, {required this.onFailure}) : super(const []) {
    tracking.addListener(_sync);
    _sync();
  }
  final ContentTracking tracking;
  final VoidCallback onFailure;
  String? _key;
  int _revision = 0;
  void _sync() {
    final owner = tracking.owner;
    final key = tracking.enabled && owner != null
        ? 'content.search.$owner'
        : null;
    if (key == _key) return;
    _key = key;
    final revision = ++_revision;
    value = const [];
    if (key != null) unawaited(_storage(_load(key, revision), revision));
  }

  Future<void> _storage(Future<void> operation, int revision) async {
    try {
      await operation;
    } on FileSystemException {
      if (revision == _revision) onFailure();
    } on HiveError {
      if (revision == _revision) onFailure();
    }
  }

  Future<void> _load(String key, int revision) async {
    final box = await appBox();
    if (revision != _revision) return;
    final stored = box.get(key);
    if (stored is List) value = stored.whereType<String>().take(12).toList();
  }

  Future<void> save(String input) async {
    final key = _key;
    if (key == null) return;
    final term = input.trim();
    if (term.runes.length > 120) return;
    final revision = ++_revision;
    await _storage(_write(key, term, revision), revision);
  }

  Future<void> _write(String key, String term, int revision) async {
    final box = await appBox();
    if (revision != _revision) return;
    if (term.isEmpty) {
      value = const [];
      await box.delete(key);
      return;
    }
    final stored = box.get(key);
    value = recentSearches(
      stored is List ? stored.whereType<String>().toList() : const [],
      term,
    );
    await box.put(key, value);
  }

  @override
  void dispose() {
    _revision++;
    tracking.removeListener(_sync);
    super.dispose();
  }
}
