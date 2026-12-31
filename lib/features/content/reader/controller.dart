import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/data/hive.dart';

import '../browse/catalog.dart' show playableUnit;
import '../content.dart';
import '../downloads/downloads.dart';
import '../playback/policy.dart' show protectedMedia;
import '../tracking/tracking.dart';
import 'reading.dart';

bool _canRead(ContentItem item, ContentUnit unit) =>
    !protectedMedia(unit.data) &&
    (unit.provider.isEmpty || unit.provider == item.provider) &&
    (item.data['offline'] == true
        ? unit.downloadable && unit.license.isNotEmpty
        : playableUnit(item, unit));

class NovaReaderController extends ChangeNotifier {
  NovaReaderController({
    required this.item,
    required ContentUnit unit,
    required List<ContentUnit> units,
    ContentRepository? repository,
    this.nextPage,
  }) : _repository = repository ?? ContentRepository.instance,
       requested = unit,
       chapters = orderedChapters([
         ...units.where((row) => _canRead(item, row)),
         unit,
       ]),
       settings = ReaderSettings(item.kind, null),
       owner = ContentTracking.instance.owner;

  final ContentItem item;
  final String? owner;
  final _tracking = ContentTracking.instance;
  final ContentRepository _repository;
  List<ContentUnit> chapters;
  ContentUnit requested;
  ContentUnit? active;
  ReaderSettings settings;
  int? nextPage;
  int chapterIndex = 0, index = 0, direction = 1;
  double fraction = 0;
  bool local = false, loading = true, loadingMore = false, moreFailed = false;
  bool _disposed = false, _present = false, _complete = false;
  bool _savingHistory = false;
  String? error;
  Set<int> marks = {};
  ContentData? _markTimes;
  Timer? _save, _expiry;
  Completer<void>? _abort;
  Completer<void>? _restoring;
  Box? _box;
  void Function()? onSaveError;
  int get count => active?.pages.length ?? 0;
  String caption(int page) {
    final captions = active?.data['pageCaptions'];
    return captions == null ? '' : captions[page] as String;
  }

  bool get previous => chapterIndex > 0;
  bool get next => chapterIndex + 1 < chapters.length || nextPage != null;
  bool get _valid =>
      !_disposed && error != 'account' && _tracking.owner == owner;
  bool get _history =>
      owner != null &&
      _tracking.ready &&
      _tracking.enabled &&
      !_tracking.hidden(item.id);
  bool get complete => _complete;
  late final String _scope = 'reader_v1:${_digest([owner])}';
  String get _preferences => '$_scope:${item.kind.name}';
  late String _key;
  static String _digest(List<String?> value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();

  Future<void> start() async {
    _tracking.addListener(_ownerChanged);
    if (!_valid) {
      _ownerChanged();
      return;
    }
    try {
      _box = await appBox();
      if (!_valid) return;
      settings = ReaderSettings(item.kind, _box!.get(_preferences));
    } on Exception {
      if (_valid) onSaveError?.call();
    } on HiveError {
      if (_valid) onSaveError?.call();
    }
    // Do not let page one overwrite the saved position during a cold start.
    if (_valid && owner != null && !_tracking.ready && !_tracking.diskError) {
      _restoring = Completer<void>();
      await _restoring!.future;
    }
    if (_valid) await open(requested);
  }

  void _ownerChanged() {
    if (!_valid || _tracking.ready || _tracking.diskError) {
      _restoring?.complete();
      _restoring = null;
    }
    if (_valid && _savingHistory != _history) {
      _savingHistory = _history;
      if (!_savingHistory) {
        _save?.cancel();
        _save = null;
        _pending = _last = null;
      } else if (active != null) {
        // Repaint the current anchor after opt-in, even if the reader stays
        // on the same page. Only decoded pixels can supply the first sync.
        notifyListeners();
      }
    }
    if (_valid && active != null && _restoreMarks()) notifyListeners();
    if (_valid || _disposed || error == 'account') return;
    _abort?.complete();
    _abort = null;
    _save?.cancel();
    _expiry?.cancel();
    active = null;
    marks = {};
    loading = false;
    error = 'account';
    notifyListeners();
  }

  void savePreferences() {
    if (!_valid) return;
    unawaited(_put(_preferences, settings.serialize()));
    notifyListeners();
  }

  Future<bool> _put(String key, Object value) async {
    final box = _box;
    if (box == null) return false;
    try {
      await box.put(key, value);
      return true;
    } on Exception {
      if (_valid) onSaveError?.call();
      return false;
    } on HiveError {
      if (_valid) onSaveError?.call();
      return false;
    }
  }

  bool _restoreMarks() {
    if (!_tracking.ready || _tracking.diskError || owner == null) return false;
    final times = _tracking.bookmarks(item.id, requested.id);
    if (identical(times, _markTimes)) return false;
    _markTimes = times;
    final next = <int>{};
    if (times != null) {
      for (final entry in times.entries) {
        if ((entry.value as int) <= 0) continue;
        final page = int.parse(entry.key);
        if (page <= count) next.add(page);
      }
    }
    if (setEquals(marks, next)) return false;
    marks = next;
    return true;
  }

  Future<void> _importMarks(String key, String unitId, Set<int> pages) async {
    final box = _box!;
    for (final page in pages) {
      if (!_valid || !_tracking.ready || _tracking.diskError) return;
      // A synced removal is newer than every pre-sync local bookmark.
      if (_tracking.bookmarks(item.id, unitId)?.containsKey('$page') == true) {
        continue;
      }
      await _tracking.bookmark(item, unitId, page, true);
    }
    if (!_valid || _tracking.diskError || !box.isOpen) return;
    try {
      await box.delete(key);
    } on Exception {
      if (_valid) onSaveError?.call();
    } on HiveError {
      if (_valid) onSaveError?.call();
    }
  }

  Future<void> toggleMark(int page) async {
    if (!_valid || page < 1 || page > count) return;
    if (owner != null) {
      if (_tracking.ready && !_tracking.diskError) {
        await _tracking.bookmark(item, requested.id, page, !marks.contains(page));
      }
      if (_valid && (!_tracking.ready || _tracking.diskError)) onSaveError?.call();
      return;
    }
    final key = _key;
    final changed = {...marks};
    if (!changed.remove(page)) changed.add(page);
    final ok = await _put('$key:marks', changed.toList()..sort());
    if (ok && _valid && _key == key) {
      marks = changed;
      notifyListeners();
    }
  }

  Future<void> more() => _loadChapters(seekNext: false);

  Future<void> _loadChapters({required bool seekNext}) async {
    if (!_valid || nextPage == null || loadingMore) return;
    final current = _abort;
    loadingMore = true;
    moreFailed = false;
    notifyListeners();
    try {
      // Detail may embed several full API pages. Continue through overlaps,
      // but don't spin if a provider ignores its page argument.
      final seen = <String>{};
      while (nextPage != null) {
        final page = nextPage!;
        final result = await _repository.units(
          item.id,
          page: page,
          abortTrigger: current?.future,
        );
        if (!_valid || current != _abort) return;
        nextPage = result.more && page < 10000 ? page + 1 : null;
        chapters = orderedChapters([
          ...chapters,
          ...result.items.where((row) => _canRead(item, row)),
        ]);
        chapterIndex = chapters.indexWhere((u) => u.id == requested.id);
        if (!seekNext || nextPage == null || chapterIndex + 1 < chapters.length) {
          break;
        }
        if (seen.length >= 7 ||
            !seen.add(_digest([for (final u in result.items) u.id]))) {
          moreFailed = true;
          break;
        }
      }
    } on ContentFailure {
      if (_valid && current == _abort) moreFailed = true;
    } finally {
      loadingMore = false;
      if (_valid) notifyListeners();
    }
  }

  Future<void> adjacent(int delta) async {
    if (!_valid || loading || loadingMore) return;
    final current = _abort;
    if (delta > 0 && chapterIndex + 1 >= chapters.length) {
      await _loadChapters(seekNext: true);
    }
    if (!_valid || current != _abort) return;
    final target = chapterIndex + delta;
    if (target >= 0 && target < chapters.length) await open(chapters[target]);
  }

  Future<void> open(ContentUnit unit, {bool refresh = false}) async {
    if (!_valid) return;
    flush();
    _expiry?.cancel();
    _abort?.complete();
    moreFailed = false;
    final request = _abort = Completer<void>();
    final target = chapters.indexWhere((u) => u.id == unit.id);
    direction = target < chapterIndex ? -1 : 1;
    chapterIndex = target;
    requested = unit;
    _key = '$_scope:${_digest([item.id, unit.id])}';
    _setPresence(false);
    active = null;
    loading = true;
    error = null;
    marks = {};
    _markTimes = null;
    notifyListeners();
    try {
      if (!item.readable ||
          protectedMedia(item.data) ||
          protectedMedia(unit.data) ||
          unit.release?.isAfter(DateTime.now()) == true ||
          (unit.provider.isNotEmpty && unit.provider != item.provider)) {
        throw const ContentFailure('rights');
      }
      final saved = await ContentDownloads.instance.local(item.id, unit.id);
      if (!_valid || request.isCompleted) return;
      if (saved == null && item.data['offline'] == true)
        throw const ContentFailure('missing_download');
      final resolved =
          saved ??
          (!refresh &&
                  unit.pages.isNotEmpty &&
                  unit.expiresAt?.isAfter(DateTime.now()) != false
              ? unit
              : await _repository.resolve(
                  item.id,
                  unit.id,
                  refresh: refresh,
                  abortTrigger: request.future,
                ));
      if (!_valid || request.isCompleted) return;
      if (item.provider.isNotEmpty && resolved.provider != item.provider) {
        throw const ContentFailure('rights');
      }
      local = saved != null;
      final expected = unit.integer('pageCount');
      if (!local && expected > 0 && expected != resolved.pages.length) {
        throw const ContentFailure('invalid_page');
      }
      validateChapter(
        resolved,
        id: unit.id,
        local: local,
        now: DateTime.now(),
      );
      final savedPage = _history ? _tracking.position(item.id, unit.id) : 0;
      final page = savedPage.clamp(1, resolved.pages.length);
      index = page - 1;
      fraction = savedPage == page
          ? _tracking.readingFraction(item.id, unit.id) ??
                savedFraction(_box?.get(_key), page)
          : 0;
      final stored = _box?.get('$_key:marks');
      if (stored is List) {
        final legacy = stored
            .whereType<int>()
            .where((i) => i > 0 && i <= resolved.pages.length)
            .toSet();
        if (owner == null || !_tracking.ready || _tracking.diskError) {
          marks = legacy;
        } else {
          unawaited(_importMarks('$_key:marks', unit.id, legacy));
        }
      }
      _complete = false;
      _savingHistory = _history;
      _pending = null;
      _last = null;
      active = resolved;
      _restoreMarks();
      checkAccess();
      _setPresence(active != null);
    } on Exception catch (e) {
      if (!_valid || request.isCompleted) return;
      error = e is ContentFailure ? e.code : 'unavailable';
    } finally {
      if (_valid && !request.isCompleted) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void _setPresence(bool value) {
    if (_present == value || _tracking.owner != owner) return;
    _present = value;
    _tracking.presence(item, active: value);
  }

  void checkAccess() {
    final unit = active;
    if (!_valid || unit == null) return;
    final end = chapterDeadline(unit, local: local);
    if (end == null) return;
    _expiry?.cancel();
    final remaining = end.difference(DateTime.now());
    if (remaining > Duration.zero) {
      _expiry = Timer(remaining, checkAccess);
      return;
    }
    flush();
    active = null;
    error = 'expired';
    _setPresence(false);
    notifyListeners();
  }

  ({int page, double y, bool done})? _pending, _last;

  /// Called only after real pixels at the reading anchor have been decoded;
  /// thumbnail prefetch, scrubbing and failed pages never advance history.
  void viewed(int position, double offset, {required bool atEnd}) {
    if (!_valid || active == null || position < 0 || position >= count) return;
    final changed = index != position || _complete != atEnd;
    index = position;
    fraction = offset;
    _complete = atEnd;
    final snapshot = (page: atEnd ? count : index + 1, y: offset, done: atEnd);
    if (snapshot != _pending && snapshot != _last && _history) {
      final singleView =
          count == 1 || (count == 2 && settings.mode == ReadingMode.spread);
      if (_last == null &&
          singleView &&
          atEnd &&
          !_tracking.completed(item.id, active!.id)) {
        // A single image or spread can already be at the end on first paint.
        // Record its actual start separately; a prefetch is never a view.
        _pending = (page: 1, y: 0.0, done: false);
        flush();
      }
      _pending = snapshot;
      if (_last == null || !atEnd && _last!.done) {
        flush();
      } else if (singleView && atEnd) {
        _save ??= Timer(const Duration(seconds: 7), flush);
      } else {
        _save ??= Timer(const Duration(milliseconds: 650), flush);
      }
    } else if (snapshot == _last && _pending != null) {
      _pending = null;
      _save?.cancel();
      _save = null;
    }
    if (changed) notifyListeners();
  }

  void flush() {
    _save?.cancel();
    _save = null;
    final snapshot = _pending;
    final unit = active;
    if (snapshot == null ||
        unit == null ||
        !_valid ||
        !_history ||
        snapshot == _last)
      return;
    _pending = null;
    unawaited(_put(_key, {'page': snapshot.page, 'fraction': snapshot.y}));
    unawaited(_progress(unit, snapshot.page, snapshot.y, snapshot.done));
    _last = snapshot;
  }

  Future<void> _progress(
    ContentUnit unit,
    int page,
    double offset,
    bool done,
  ) async {
    try {
      await _tracking.progress(
        item,
        unit,
        position: page,
        total: unit.pages.length,
        complete: done,
        fraction: offset,
      );
    } on Exception {
      if (_valid) onSaveError?.call();
    }
  }

  @override
  void dispose() {
    flush();
    _disposed = true;
    _tracking.removeListener(_ownerChanged);
    _restoring?.complete();
    _setPresence(false);
    _expiry?.cancel();
    _abort?.complete();
    super.dispose();
  }
}
