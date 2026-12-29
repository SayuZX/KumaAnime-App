import 'package:flutter/foundation.dart';

typedef CatalogPage<T> = ({List<T> items, bool hasNextPage});

enum CatalogLoad { loaded, failed, superseded }

/// A search temporarily covers the browsing feed, including any pending page.
/// Replacing a feed invalidates all its requests, even for the same query.
class CatalogController<T> extends ChangeNotifier {
  CatalogController({
    required this.fetchPage,
    required this.isOnline,
    this.idOf,
    this.checkNextPageConnection = false,
  });

  final Future<CatalogPage<T>> Function(int page, String? query) fetchPage;
  final Future<bool> Function() isOnline;
  final String Function(T item)? idOf;
  final bool checkNextPageConnection;

  var _browse = _Feed<T>();
  _Feed<T>? _search;
  bool _disposed = false;

  _Feed<T> get _visible => _search ?? _browse;
  String? get query => _search?.query;
  List<T> get items => _visible.items;
  bool get loading => _visible.loading;
  bool get offline => _visible.offline;
  Object? get failure => _visible.failure;
  bool get hasNextPage => _visible.hasNextPage;
  ValueListenable<bool> get loadingMore => _visible.loadingMore;

  bool _current(_Feed<T> feed) =>
      !_disposed && (feed == _browse || feed == _search);

  void _publish(_Feed<T> feed) {
    if (feed == _visible) notifyListeners();
  }

  Future<CatalogLoad> reload({
    Future<CatalogPage<T>?> Function()? readCache,
    void Function(List<T>)? writeCache,
  }) {
    _search?.dispose();
    _search = null;
    _browse.dispose();
    final feed = _browse = _Feed<T>();
    notifyListeners();
    return feed.refresh = _firstPage(feed, readCache, writeCache);
  }

  void clearSearch() {
    if (_search == null) return;
    _search!.dispose();
    _search = null;
    notifyListeners();
  }

  Future<void> search(String input) async {
    final text = input.trim();
    if (text.isEmpty) {
      clearSearch();
      return;
    }
    if (query == text && loading) return;
    _search?.dispose();
    final feed = _search = _Feed<T>(query: text);
    notifyListeners();
    await _firstPage(feed, null, null);
  }

  Future<CatalogLoad> _firstPage(
    _Feed<T> feed,
    Future<CatalogPage<T>?> Function()? readCache,
    void Function(List<T>)? writeCache,
  ) async {
    if (readCache != null) {
      final cached = await readCache();
      if (!_current(feed)) return CatalogLoad.superseded;
      if (cached != null && cached.items.isNotEmpty) {
        feed.replace(cached);
        _publish(feed);
      }
    }
    if (feed.query == null) {
      final online = await isOnline();
      if (!_current(feed)) return CatalogLoad.superseded;
      if (!online) {
        if (feed.items.isEmpty) {
          feed.offline = true;
          feed.loading = false;
          _publish(feed);
        }
        return CatalogLoad.failed;
      }
    }
    final CatalogPage<T> page;
    try {
      page = await fetchPage(1, feed.query);
    } catch (error) {
      if (!_current(feed)) return CatalogLoad.superseded;
      if (feed.items.isEmpty) {
        feed.failure = error;
        feed.loading = false;
        _publish(feed);
      }
      return CatalogLoad.failed;
    }
    if (!_current(feed)) return CatalogLoad.superseded;
    feed.replace(page);
    writeCache?.call(page.items);
    _publish(feed);
    return CatalogLoad.loaded;
  }

  Future<CatalogLoad> loadMore() async {
    final feed = _visible;
    if (!feed.hasNextPage || feed.loadingMore.value) {
      return CatalogLoad.superseded;
    }
    feed.loadingMore.value = true;
    try {
      // Don't append to a cached list that the first page is about to replace.
      if (feed.refresh != null) {
        await feed.refresh;
        feed.refresh = null;
        if (!_current(feed) || !feed.hasNextPage) return CatalogLoad.superseded;
      }
      if (checkNextPageConnection) {
        final online = await isOnline();
        if (!_current(feed)) return CatalogLoad.superseded;
        if (!online) return CatalogLoad.failed;
      }
      final page = await fetchPage(feed.nextPage, feed.query);
      if (!_current(feed)) return CatalogLoad.superseded;
      feed.append(page, idOf);
      _publish(feed);
      return CatalogLoad.loaded;
    } catch (_) {
      return _current(feed) ? CatalogLoad.failed : CatalogLoad.superseded;
    } finally {
      if (_current(feed)) feed.loadingMore.value = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _browse.dispose();
    _search?.dispose();
    super.dispose();
  }
}

class _Feed<T> {
  _Feed({this.query});

  final String? query;
  List<T> items = const [];
  int nextPage = 2;
  bool hasNextPage = false;
  bool loading = true;
  bool offline = false;
  Object? failure;
  Future<CatalogLoad>? refresh;
  ValueNotifier<bool>? _loadingMore;
  ValueNotifier<bool> get loadingMore => _loadingMore ??= ValueNotifier(false);
  Set<String>? _ids;

  void replace(CatalogPage<T> page) {
    items = page.items;
    hasNextPage = page.hasNextPage;
    loading = false;
  }

  void append(CatalogPage<T> page, String Function(T)? idOf) {
    // Providers may return fixed-length or shared lists. Own only the pages
    // that actually grow, and index each previous ID just once.
    if (nextPage == 2) items = List<T>.of(items);
    if (idOf == null) {
      items.addAll(page.items);
    } else {
      final ids = _ids ??= items.map(idOf).toSet();
      for (final item in page.items) {
        if (ids.add(idOf(item))) items.add(item);
      }
    }
    nextPage++;
    hasNextPage = page.hasNextPage;
  }

  void dispose() => _loadingMore?.dispose();
}

/// Prefetch and the picker share one request. Empty or failed results retry
/// on the next open; successful options live only as long as the catalog.
class CatalogOptions<T> {
  CatalogOptions(this._fetch);

  final Future<List<T>> Function() _fetch;
  Future<List<T>>? _pending;

  Future<List<T>> load() => _pending ??= _load();

  Future<List<T>> _load() async {
    try {
      final options = await Future.sync(_fetch);
      if (options.isEmpty) _pending = null;
      return options;
    } catch (_) {
      _pending = null;
      rethrow;
    }
  }
}
