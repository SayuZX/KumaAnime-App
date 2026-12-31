import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/loadingState.dart';
import 'package:kumaanime/core/commons/types.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';
import 'package:kumaanime/core/database/anilist/home_feed.dart';
import 'package:kumaanime/core/database/anilist/login.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';

class MainNavProvider extends ChangeNotifier {
  MainNavProvider({
    HomeFeedRepository? repository,
    AniListLogin? login,
    WatchHistory? history,
  }) : _history = history ?? WatchHistory.instance,
       _feed = repository ?? HomeFeedRepository(),
       _login = login ?? AniListLogin();

  final WatchHistory _history;
  final HomeFeedRepository _feed;
  final AniListLogin _login;
  bool _disposed = false;
  int _historyRequest = 0;
  int _homeRequest = 0;
  Future<void>? _discovery;
  bool get isAndroid => Platform.isAndroid;
  bool _loggedIn = false;
  bool get loggedIn => _loggedIn;
  UserModal? _profile;

  final currentlyAiring = AnimeListData<HomePageList>();
  final recentlyWatched = AnimeListData<WatchHistoryEntry>();
  Map<int, int> _watchedById = const {};
  int? watchedEpisodes(int id) => _watchedById[id];
  final plannedList = AnimeListData<HomePageList>();
  List<TrendingResult> _trending = [];
  List<TrendingResult> get trendingList => _trending;
  List<AnilistRecommendations> _recommended = [];
  List<AnilistRecommendations> get recommendedListData => _recommended;
  List<RecentlyUpdatedResult> _updated = [];
  List<RecentlyUpdatedResult> get recentlyUpdatedListData => _updated;
  List<SubIndoAnime> _fallback = [];
  List<SubIndoAnime> get fallbackOngoing => _fallback;
  bool get usingFallbackSource => _fallback.isNotEmpty;
  bool get discoverDataLoaded =>
      _trending.isNotEmpty || _updated.isNotEmpty || _recommended.isNotEmpty;
  bool get discoverLoading => _discovery != null;
  bool _discoverFailed = false;
  bool get discoverFailed => _discoverFailed;

  Future<void> init() {
    _history.revision.removeListener(_reloadHistory);
    _history.revision.addListener(_reloadHistory);
    return refreshHome();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_historyRequest;
    ++_homeRequest;
    _history.revision.removeListener(_reloadHistory);
    super.dispose();
  }

  Future<bool> isConnectedToInternet() async {
    try {
      final result = await InternetAddress.lookup('google.com').timeout(
        const Duration(seconds: 3),
      );
      return result.firstOrNull?.rawAddress.isNotEmpty ?? false;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  Future<void> _reloadHistory() async {
    final request = ++_historyRequest;
    try {
      final watched = await _history.recent();
      if (request != _historyRequest) return;
      if (identical(recentlyWatched.items, watched) &&
          recentlyWatched.state.isLoaded)
        return;
      recentlyWatched.replace(watched);
      _watchedById = {
        for (final item in watched)
          if (item.id > 0) item.id: item.watched,
      };
      notifyListeners();
    } catch (error) {
      if (request != _historyRequest) return;
      recentlyWatched.state = LoadingState.error;
      Logs.app.log('Error fetching watched list. $error');
      notifyListeners();
    }
  }

  Future<void> refreshHome() async {
    final request = ++_homeRequest;
    // Local history is useful even if DNS has not finished or is offline.
    await (_reloadHistory(), _loadHome(request)).wait;
  }

  Future<void> _loadHome(int request) async {
    final online = await isConnectedToInternet();
    if (request != _homeRequest) return;
    if (!online) {
      AppNotification.warning(
        "You're offline. Connect to the internet and try again.",
      );
      currentlyAiring.state = plannedList.state = LoadingState.error;
      notifyListeners();
      return;
    }

    try {
      await _restoreProfile(request).timeout(const Duration(seconds: 6));
    } on Exception catch (error) {
      Logs.app.log('[HOME] Profile unavailable: ${error.runtimeType}');
    }
    if (request != _homeRequest) return;
    final name = _profile?.name;
    currentlyAiring.state = plannedList.state = LoadingState.loading;
    final (airing, planned) = await (
      _fetch('currently airing', _feed.airing),
      name == null
          ? Future.value(<HomePageList>[])
          : _fetch('planned', () => _feed.planned(name)),
    ).wait;
    if (request != _homeRequest) return;
    currentlyAiring.replace(airing);
    plannedList.replace(planned);
    notifyListeners();

    final historyFailed = recentlyWatched.state.isError;
    if (historyFailed &&
        airing == null &&
        planned == null &&
        currentUserSettings?.showErrors == true) {
      AppNotification.error("Couldn't load home data. Is Anilist down?");
    }
    if ((historyFailed || airing == null || planned == null) &&
        currentUserSettings?.enableLogging == true) {
      await Logs.app.writeLog();
    }
  }

  Future<void> _restoreProfile(int request) async {
    final connected = await _login.isAnilistLoggedIn();
    if (request != _homeRequest) return;
    if (_loggedIn != connected) {
      _loggedIn = connected;
      notifyListeners();
    }
    if (!connected) {
      _profile = null;
      return;
    }
    if (_profile != null) return;
    try {
      final profile = await _login.getUserProfile();
      if (request != _homeRequest) return;
      storedUserData = _profile = profile;
      Logs.app.log('[AUTHENTICATION] ${profile.name} Login Successful');
    } catch (error) {
      if (request != _homeRequest) return;
      if (error is! AnilistApiException ||
          !(error.isUnauthorized ||
              error.message.toLowerCase().contains('invalid token'))) {
        AppNotification.error('couldnt load user profile');
        return;
      }
      AppNotification.warning('AniList token is invalid. Login again!');
      await _login.removeToken();
      if (request != _homeRequest) return;
      _loggedIn = false;
      notifyListeners();
    }
  }

  Future<List<T>?> _fetch<T>(
    String label,
    Future<List<T>> Function() load,
  ) async {
    try {
      return await load().timeout(const Duration(seconds: 10));
    } catch (error) {
      Logs.app.log('Error fetching $label list. $error');
      return null;
    }
  }

  Future<void> loadDiscoverItems() {
    final pending = _discovery;
    if (pending != null) return pending;
    _discoverFailed = false;
    final request = _discovery = _discover().whenComplete(() {
      _discovery = null;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
    return request;
  }

  Future<void> _discover() async {
    var failed = false;
    Future<void> section<T>(
      String name,
      Future<List<T>> Function() load,
      ValueChanged<List<T>> publish,
    ) async {
      final items = await _fetch(name, load);
      if (_disposed) return;
      if (items == null) {
        failed = true;
        return;
      }
      publish(items);
      notifyListeners();
    }

    await Future.wait([
      section('trending', _feed.trending, (items) => _trending = items),
      section('recently updated', _feed.updates, (items) => _updated = items),
      section(
        'recommended',
        _feed.recommendations,
        (items) => _recommended = items,
      ),
    ]);
    if (_disposed) return;
    if (discoverDataLoaded) {
      if (usingFallbackSource) _fallback = [];
      return;
    }
    if (usingFallbackSource) return;
    final fallback = await _fetch('fallback', _feed.fallback);
    if (_disposed) return;
    _fallback = fallback ?? [];
    _discoverFailed = !usingFallbackSource && failed;
  }
}

class AnimeListData<T> {
  List<T> items = const [];
  LoadingState state = LoadingState.loading;

  void replace(List<T>? result) {
    items = result ?? const [];
    state = result == null ? LoadingState.error : LoadingState.loaded;
  }
}
