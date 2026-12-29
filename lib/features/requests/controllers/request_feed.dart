import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/social/socialService.dart';

class RequestFeed extends ChangeNotifier {
  RequestFeed({bool review = false}) : _openReview = review {
    SocialService.instance.profileNotifier.addListener(_session);
    _session();
  }

  final _service = AnimeRequestService.instance;
  StreamSubscription<RequestWindow>? _subscription;
  Completer<void>? _refresh;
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
  Object? error;
  RequestFilter filter = const RequestFilter();
  String _query = '';
  List<ContentRequest> _items = const [];
  List<ContentRequest> results = const [];
  bool get signedIn => _owner != null;
  bool get searching => _query.isNotEmpty;

  void _session() {
    final owner = _service.uid;
    if (_owner == owner) return;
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
      _listen();
    } else {
      _stop();
    }
  }

  void _stop() {
    ++_revision;
    _subscription?.cancel();
    _subscription = null;
    _complete();
  }

  void _complete() {
    _refresh?.complete();
    _refresh = null;
  }

  void select({required RequestFilter next, bool admin = false}) {
    if (admin && !canReview) return;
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
    final reload = signedIn &&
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
  }

  Future<void> refresh() {
    if (!_visible) return Future.value();
    _limit = AnimeRequestService.pageSize;
    return _listen();
  }

  Future<void> more() {
    if (!_visible || !hasMore || loading) return Future.value();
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
    final saved = await _service.cachedRequests();
    if (_revision != revision) return;
    if (saved.length > 1) saved.sort((a, b) => _score(b).compareTo(_score(a)));
    _items = saved;
    _filterResults();
    loading = false;
    cached = saved.isNotEmpty;
    notifyListeners();
  }

  Future<void> _checkReview(int revision) async {
    final allowed = await _service.canModerate();
    if (revision != _revision) return;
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

  Future<void> _listen() async {
    _stop();
    final revision = _revision;
    final owner = _owner;
    error = null;
    loading = true;
    if (owner == null) {
      notifyListeners();
      return _readCache(revision);
    }
    if (_limit == AnimeRequestService.pageSize) {
      unawaited(_checkReview(revision));
    }
    final pending = _refresh = Completer<void>();
    _subscription = _service
        .watchFeed(filter, _limit, _query)
        .listen(
          (page) {
            if (_revision != revision || owner != _service.uid) return;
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
          },
          onError: (Object failure) {
            if (_revision != revision) return;
            loading = false;
            error = failure;
            _complete();
            notifyListeners();
          },
        );
    notifyListeners();
    await pending.future;
  }

  @override
  void dispose() {
    SocialService.instance.profileNotifier.removeListener(_session);
    _stop();
    super.dispose();
  }
}
