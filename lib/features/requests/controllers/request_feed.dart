import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';

enum RequestFeedFailure { timeout, denied, unavailable }

class RequestFeed extends ChangeNotifier {
  RequestFeed({bool review = false, RequestFeedSource? source})
    : _source = source ?? AnimeRequestService.instance,
      _openReview = review {
    _source.sessionChanges.addListener(_session);
    _session();
  }

  static const _firstResponse = Duration(seconds: 12);
  final RequestFeedSource _source;
  StreamSubscription<RequestWindow>? _subscription;
  Completer<void>? _refresh;
  Timer? _deadline;
  String? _owner;
  int _revision = 0;
  int _limit = AnimeRequestService.pageSize;
  bool _visible = false;
  bool _openReview;
  bool canReview = false;
  bool reviewing = false;
  bool loading = true;
  bool hasMore = false;
  bool cached = false;
  RequestFeedFailure? error;
  RequestFilter filter = const RequestFilter();
  String _query = '';
  List<ContentRequest> _items = const [];
  List<ContentRequest> results = const [];
  String? get owner => _owner;
  bool get signedIn => _owner != null;
  bool get searching => _query.isNotEmpty;
  bool get paginating => _limit > AnimeRequestService.pageSize;

  void _session() {
    final owner = _source.uid;
    if (_owner == owner) return;
    if (_owner != null) _openReview = false;
    _owner = owner;
    canReview = reviewing = false;
    filter = const RequestFilter();
    _query = '';
    _reset();
  }

  void resume(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (visible) {
      unawaited(_listen());
    } else {
      _stop();
    }
  }

  bool _current(int revision) {
    if (_revision != revision) return false;
    if (_owner == _source.uid) return true;
    _session();
    return false;
  }

  void _stop() {
    ++_revision;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _complete();
  }

  void _complete() {
    _deadline?.cancel();
    _deadline = null;
    _refresh?.complete();
    _refresh = null;
  }

  void select({
    required RequestFilter next,
    bool admin = false,
    bool clearSearch = false,
  }) {
    if (admin && !canReview) return;
    _openReview = false;
    if (clearSearch) _query = '';
    filter = next;
    reviewing = admin;
    _reset();
  }

  void _reset() {
    _limit = AnimeRequestService.pageSize;
    _items = results = const [];
    cached = hasMore = false;
    if (_visible) {
      unawaited(_listen());
      return;
    }
    _stop();
    loading = true;
    error = null;
    notifyListeners();
  }

  void search(String text) {
    final query = text.toLowerCase().trim();
    if (_query == query) return;
    final reload =
        signedIn &&
        RequestFilter.searchKey(query) != RequestFilter.searchKey(_query);
    _query = query;
    if (reload) {
      _reset();
      return;
    }
    _filterResults();
    notifyListeners();
  }

  void _filterResults() {
    results = _items
        .where(
          (item) => filter.accepts(item, _owner, _query, reviewing: reviewing),
        )
        .toList(growable: false);
    if (!signedIn && results.length > 1) {
      results.sort((a, b) => _score(b).compareTo(_score(a)));
    }
  }

  Future<void> refresh() {
    if (!_visible) return Future.value();
    _limit = AnimeRequestService.pageSize;
    return _listen();
  }

  Future<void> retry() {
    if (!_visible || loading) return Future.value();
    return _listen();
  }

  Future<void> more() {
    if (!_visible || !hasMore || loading || error != null)
      return Future.value();
    _limit += AnimeRequestService.pageSize;
    return _listen();
  }

  int _score(ContentRequest item) => switch (filter.order) {
    RequestOrder.newest => item.createdAt?.millisecondsSinceEpoch ?? 0,
    RequestOrder.updated => item.updatedAt?.millisecondsSinceEpoch ?? 0,
    RequestOrder.trending => item.trendingScore,
    RequestOrder.priority => item.priorityScore,
    RequestOrder.mostRequested => item.votes,
  };

  Future<void> _readCache(int revision) async {
    try {
      final saved = await _source.cachedRequests();
      if (!_current(revision)) return;
      _items = saved;
      _filterResults();
      loading = false;
      cached = saved.isNotEmpty;
      _complete();
      notifyListeners();
    } on Exception catch (failure) {
      _failed(revision, failure);
    }
  }

  Future<void> _checkReview(int revision) async {
    bool allowed;
    try {
      allowed = await _source.canModerate();
    } on Exception {
      allowed = false;
    }
    if (!_current(revision)) return;
    final initial = _openReview;
    _openReview = false;
    if (allowed == canReview && !initial) return;
    canReview = allowed;
    if (initial && allowed) {
      select(
        next: const RequestFilter(order: RequestOrder.priority),
        admin: true,
      );
      return;
    }
    if (!allowed && reviewing) {
      select(next: const RequestFilter());
      return;
    }
    notifyListeners();
  }

  void _failed(int revision, Object failure) {
    if (!_current(revision)) return;
    _stop();
    loading = false;
    error = switch (failure) {
      TimeoutException() || FirebaseException(code: 'deadline-exceeded') =>
        RequestFeedFailure.timeout,
      FirebaseException(code: 'permission-denied' || 'unauthenticated') =>
        RequestFeedFailure.denied,
      _ => RequestFeedFailure.unavailable,
    };
    if (error == RequestFeedFailure.denied) {
      canReview = reviewing = false;
      _items = results = const [];
      cached = hasMore = false;
      _limit = AnimeRequestService.pageSize;
    }
    notifyListeners();
  }

  void _accept(int revision, RequestWindow page) {
    if (!_current(revision)) return;
    // A locally empty snapshot is not proof that the server has no matches.
    if (loading && page.cached && page.items.isEmpty && _items.isEmpty) return;
    if (!page.cached || page.items.length >= _items.length) {
      _items = page.items;
      hasMore = page.hasMore;
      _filterResults();
    }
    cached = page.cached;
    loading = false;
    error = null;
    _complete();
    notifyListeners();
  }

  Future<void> _listen() {
    _stop();
    final revision = _revision;
    error = null;
    loading = true;
    final pending = _refresh = Completer<void>();
    // Only bound the first useful snapshot. Live subscriptions can legitimately
    // stay quiet for hours after that, including while waiting to reconnect.
    _deadline = Timer(_firstResponse, () {
      _failed(revision, TimeoutException('request_feed', _firstResponse));
    });
    if (!signedIn) {
      unawaited(_readCache(revision));
    } else {
      unawaited(_checkReview(revision));
      try {
        _subscription = _source
            .watchFeed(filter, _limit, _query)
            .listen(
              (page) => _accept(revision, page),
              onError: (Object failure) => _failed(revision, failure),
              onDone: () {
                if (_current(revision) && loading) {
                  _failed(revision, StateError('request_feed_closed'));
                }
              },
            );
      } on Exception catch (failure) {
        _failed(revision, failure);
        return pending.future;
      }
    }
    notifyListeners();
    return pending.future;
  }

  @override
  void dispose() {
    _source.sessionChanges.removeListener(_session);
    _stop();
    super.dispose();
  }
}
