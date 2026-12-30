import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'collection.dart';

export 'collection.dart' show WatchStatus, ReadStatus;
export 'library.dart'
    show ContentTrackingActions, NovaContentLibraryPage, trackingStatusLabel;

class ContentTracking extends ChangeNotifier with WidgetsBindingObserver {
  ContentTracking._();
  static final instance = ContentTracking._();
  final _social = SocialService.instance;
  final _settings = NChatSettings.instance;
  TrackingCollection _collection = TrackingCollection();
  Box? _box;
  String? _uid;
  Timer? _retry, _refresh;
  int _failures = 0;
  bool _started = false,
      _running = false,
      _again = false,
      _offline = false,
      _diskError = false;
  bool _foreground = true;
  ContentItem? _active;
  String? _published;

  String? get owner => _uid;
  bool get member {
    final user = _user;
    return user != null && !user.isAnonymous && owner == user.uid;
  }

  User? get _user =>
      FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile
      ? FirebaseAuth.instance.currentUser
      : null;
  bool get ready => _box != null;
  bool get syncing => _running;
  bool get offline => _offline;
  bool get diskError => _diskError;
  bool get enabled => _collection.enabled;
  bool get personalized => _collection.personalized;
  bool get share => _collection.share;
  bool get canShare =>
      member &&
      owner == _social.memberUid &&
      _social.profile.shareActivity &&
      _settings.loaded &&
      _settings.owner == owner &&
      _settings.text('activityPrivacy') != 'nobody' &&
      _settings.text('watchingPrivacy') != 'nobody' &&
      _settings.text('presence') != 'offline';
  List<String> get genres => _collection.genres;
  List<ContentItem> get library => _collection.library;
  List<ContentItem> get recent => _collection.recent;
  List<ContentItem> get history => _collection.history;
  List<ContentItem> get because => _collection.because;
  List<ContentItem> get continuing => _collection.continuing;
  int position(String id, String unitId) =>
      !enabled ? 0 : _collection.unit(id, unitId)?['position'] as int? ?? 0;
  int total(String id, String unitId) =>
      !enabled ? 0 : _collection.unit(id, unitId)?['total'] as int? ?? 0;
  double? readingFraction(String id, String unitId) {
    if (!enabled) return null;
    final value = _collection.unit(id, unitId)?['fraction'];
    return value is int ? value / 1000000 : null;
  }

  ContentData? bookmarks(String id, String unitId) =>
      _collection.unit(id, unitId)?['marks'] as ContentData?;

  Future<void> bookmark(ContentItem item, String unitId, int page, bool marked) =>
      _change('bookmark', {
        'unitId': unitId,
        'page': page,
        'marked': marked,
      }, item);

  bool completed(String id, String unitId) =>
      enabled && _collection.unit(id, unitId)?['complete'] == true;
  String lastUnit(String id) => enabled ? _collection.lastUnit(id) : '';
  bool hidden(String id) => _collection.hidden(id);
  bool rejected(String id) => _collection.rejected(id);
  bool favorite(String id) => _collection.favorite(id);
  bool listed(String id) => _collection.listed(id);
  bool following(String id) => _collection.following(id);
  String status(String id) => _collection.status(id);
  int rating(String id) => _collection.rating(id);
  String review(String id) => _collection.items[id]?['review'] as String? ?? '';
  List<ContentItem> recommend(List<ContentItem> candidates) =>
      _collection.rank(candidates);
  List<ContentItem> similar(ContentItem seed, List<ContentItem> candidates) =>
      _collection.rank(candidates, seed: seed);

  void start() {
    if (_started) return;
    _started = true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _social.profileNotifier.addListener(_identity);
    _settings.addListener(_privacy);
    if (FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile) {
      FirebaseAuth.instance.userChanges().listen((_) => _identity());
    }
    _identity();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _presence();
    if (_foreground) {
      unawaited(sync());
    } else {
      _refresh?.cancel();
      _retry?.cancel();
      if (_collection.pending && !_running && !_offline) unawaited(sync());
    }
  }

  void _identity() {
    final user = _user;
    final next =
        user?.uid ??
        (_social.isReady && !_social.isOnline ? _social.uid : null);
    if (next == _uid) {
      _privacy();
      return;
    }
    _retry?.cancel();
    _refresh?.cancel();
    _active = null;
    if (_published != null && _uid == _social.uid)
      _social.setActivity(_published!, null);
    final prior = _box;
    if (prior != null && prior.isOpen) unawaited(prior.close());
    _published = null;
    _uid = next;
    _box = null;
    _collection = TrackingCollection();
    _failures = 0;
    _running = _again = _offline = _diskError = false;
    notifyListeners();
    if (next != null) unawaited(_restore(next, _collection));
  }

  Future<void> _restore(String uid, TrackingCollection collection) async {
    try {
      final box = await Hive.openBox('content_v1_${trackingDigest(uid)}');
      if (collection != _collection) return;
      collection.restore(
        box.values.whereType<String>(),
        box.get('cursor', defaultValue: 0) as int,
      );
      _box = box;
      _diskError = false;
      notifyListeners();
      _presence();
    } on Exception catch (e) {
      if (collection == _collection) _storageFailure(e);
      return;
    } on HiveError catch (e) {
      if (collection == _collection) _storageFailure(e);
      return;
    }
    if (member) await sync();
  }

  void _storageFailure(Object error) {
    Logs.app.log('[CONTENT] library storage unavailable: ${error.runtimeType}');
    _diskError = true;
    _presence();
    notifyListeners();
  }

  Future<bool> _persist(Map<String, dynamic> writes) async {
    final box = _box!;
    try {
      await box.putAll(writes);
      final cleared = writes.keys
          .where((key) => writes[key] == null && box.get(key) == null)
          .toList();
      if (cleared.isNotEmpty) await box.deleteAll(cleared);
      return box == _box;
    } on Exception catch (e) {
      if (box == _box) _storageFailure(e);
      return false;
    } on HiveError catch (e) {
      if (box == _box) _storageFailure(e);
      return false;
    }
  }

  void _schedule(Duration delay) {
    _retry?.cancel();
    if (_foreground) _retry = Timer(delay, sync);
  }

  Future<void> sync() async {
    if (_diskError) {
      final uid = owner;
      if (uid != null) {
        _box = null;
        _collection = TrackingCollection();
        await _restore(uid, _collection);
      }
      return;
    }
    if (!member || !ready) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _refresh?.cancel();
    _retry?.cancel();
    final current = _collection;
    notifyListeners();
    try {
      bool more;
      do {
        _again = false;
        final batch = current.batch();
        final result = await ContentRepository.instance.command('track.sync', {
          'account': owner,
          'after': current.after,
          'changes': current.payload(batch),
        });
        if (current != _collection || !member) return;
        final cursor = current.after;
        final writes = current.merge(result, batch);
        if ((writes.length > 1 || cursor != current.after) &&
            !await _persist(writes))
          return;
        if (current != _collection) return;
        _offline = false;
        _failures = 0;
        _presence();
        more = result['more'] == true;
        if (more) notifyListeners();
      } while (member && (more || _again || current.canSend));
    } on Exception catch (error) {
      if (current != _collection) return;
      _offline = true;
      Logs.app.log(
        '[CONTENT] library sync interrupted: ${error is ContentFailure ? error.code : error.runtimeType}',
      );
      if (error is SocketException ||
          error is TimeoutException ||
          error is ContentFailure &&
              const [
                'unavailable',
                'deadline-exceeded',
                'resource-exhausted',
              ].contains(error.code)) {
        _schedule(Duration(seconds: 5 << _failures.clamp(0, 6)));
        _failures++;
      }
    } finally {
      if (current == _collection) {
        _running = false;
        if (_foreground && !_offline && !_diskError)
          _refresh = Timer(const Duration(minutes: 4), sync);
        notifyListeners();
      }
    }
  }

  Future<void> _change(String key, Object value, [ContentItem? item]) async {
    if (!ready || _diskError || owner != (_user?.uid ?? _social.uid)) return;
    final writes = _collection.change(
      key,
      value,
      DateTime.now().millisecondsSinceEpoch,
      item: item,
      queue: member,
    );
    _presence();
    notifyListeners();
    if (!await _persist(writes) || !member || _running) return;
    if (key == 'bookmark') {
      if (!_offline) unawaited(sync());
      return;
    }
    final chapterBoundary =
        key == 'progress' &&
        item?.readable == true &&
        value is ContentData &&
        (value['complete'] == true ||
            value['position'] == 1 && (value['fraction'] ?? 0) == 0);
    if (_foreground &&
        (key == 'progress' || key == 'viewed') &&
        (!chapterBoundary || _offline)) {
      if (_retry?.isActive != true) _schedule(const Duration(seconds: 5));
    } else {
      await sync();
    }
  }

  Future<void> remember(ContentItem item) async {
    if (enabled && !hidden(item.id)) await _change('viewed', true, item);
  }

  Future<void> progress(
    ContentItem item,
    ContentUnit unit, {
    required int position,
    required int total,
    bool? complete,
    double? fraction,
  }) async {
    if (!enabled ||
        hidden(item.id) ||
        unit.id.isEmpty ||
        position < (item.readable ? 1 : 0))
      return;
    final length = total.clamp(0, 2147483647);
    final offset = position.clamp(0, length > 0 ? length : 2147483647);
    final done =
        length > 0 &&
        (complete ??
            (item.readable ? offset == length : offset >= length * .95));
    final strip = item.readable && fraction != null
        ? (fraction.clamp(0.0, 1.0) * 1000000).round()
        : null;
    final previous = _collection.unit(item.id, unit.id);
    if (previous != null &&
        lastUnit(item.id) == unit.id &&
        done == previous['complete'] &&
        length == previous['total']) {
      final delta = (offset - (previous['position'] as int)).abs();
      if (delta == 0 && (strip == null || strip == previous['fraction']) ||
          !item.readable && delta < 1000 && offset != length)
        return;
    }
    await _change('progress', {
      'unitId': unit.id,
      'position': offset,
      'total': length,
      'complete': done,
      if (strip != null) 'fraction': strip,
    }, item);
  }

  Future<void> setHistory(bool value) => _change('enabled', value);
  Future<void> personalize(bool value) => _change('personalized', value);
  Future<void> setShare(bool value) => _change('share', value);
  Future<void> setGenres(List<String> values) => _change('genres', values);
  Future<void> reset() => _change('reset', true);
  Future<void> setFavorite(ContentItem item, bool value) =>
      _change('favorite', value, item);
  Future<void> setListed(ContentItem item, bool value) =>
      _change('listed', value, item);
  Future<void> follow(ContentItem item, bool value) =>
      _change('following', value, item);
  Future<void> rate(ContentItem item, int value) =>
      _change('rating', value, item);
  Future<void> setReview(ContentItem item, String value) =>
      _change('review', value, item);
  Future<void> setStatus(ContentItem item, String value) =>
      _change('status', value, item);
  Future<void> hide(ContentItem item, bool value) =>
      _change('hidden', value, item);
  Future<void> reject(ContentItem item, bool value) =>
      _change('rejected', value, item);

  void presence(ContentItem item, {required bool active}) {
    if (!active && _active?.id != item.id) return;
    _active = active ? item : null;
    _presence();
  }

  void _privacy() {
    _presence();
    notifyListeners();
  }

  void _presence() {
    final item = _active;
    if (item == null ||
        !_foreground ||
        !share ||
        !canShare ||
        hidden(item.id) ||
        _diskError) {
      if (_published != null) _social.setActivity(_published!, null);
      _published = null;
      return;
    }
    final key = item.readable ? 'reading' : 'watching';
    if (_published != null && _published != key)
      _social.setActivity(_published!, null);
    _published = key;
    final loc = lookupAppLocalizations(
      Locale(currentUserSettings?.locale == 'id' ? 'id' : 'en'),
    );
    final label = switch (item.kind) {
      ContentKind.anime => loc.ncShareTabAnime,
      ContentKind.movie => loc.ncShareMovie,
      ContentKind.series => loc.ncShareSeries,
      ContentKind.donghua => loc.trackingDonghua,
      ContentKind.manga => loc.trackingManga,
      ContentKind.manhwa => loc.trackingManhwa,
      ContentKind.manhua => loc.trackingManhua,
      ContentKind.comic => loc.trackingComic,
      ContentKind.novel => loc.trackingNovel,
    };
    _social.setActivity(key, '$label · ${item.title}');
  }
}
