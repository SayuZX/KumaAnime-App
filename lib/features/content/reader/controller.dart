import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/data/hive.dart';

import '../content.dart';
import '../downloads/downloads.dart';
import '../tracking/tracking.dart';
import 'reading.dart';

class NovaReaderController extends ChangeNotifier {
  NovaReaderController({
    required this.item,
    required ContentUnit unit,
    required List<ContentUnit> units,
    ContentRepository? repository,
    this.nextPage,
  }) : _repository = repository ?? ContentRepository.instance,
       requested = unit,
       chapters = orderedChapters([...units, unit]),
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
  String? error;
  Set<int> marks = {};
  Timer? _save, _expiry;
  Completer<void>? _abort;
  Completer<void>? _restoring;
  final _leave = Completer<void>();
  Box? _box;
  void Function()? onSaveError;
  int get count => active?.pages.length ?? 0;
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

  bool _savingMark = false;
  Future<void> toggleMark(int page) async {
    if (!_valid || page < 1 || page > count || _savingMark) return;
    _savingMark = true;
    final key = _key;
    final changed = {...marks};
    if (!changed.remove(page)) changed.add(page);
    final ok = await _put('$key:marks', changed.toList()..sort());
    _savingMark = false;
    if (ok && _valid && _key == key) {
      marks = changed;
      notifyListeners();
    }
  }

  Future<void> more() async {
    final page = nextPage;
    if (!_valid || page == null || loadingMore) return;
    loadingMore = true;
    moreFailed = false;
    notifyListeners();
    try {
      final result = await _repository.units(
        item.id,
        page: page,
        abortTrigger: _leave.future,
      );
      if (!_valid) return;
      final extended = orderedChapters([...chapters, ...result.items]);
      nextPage = result.more ? page + 1 : null;
      chapters = extended;
      chapterIndex = chapters.indexWhere((u) => u.id == requested.id);
    } on ContentFailure {
      moreFailed = true;
    } finally {
      loadingMore = false;
      if (_valid) notifyListeners();
    }
  }

  Future<void> adjacent(int delta) async {
    if (!_valid || loading || loadingMore) return;
    final current = _abort;
    if (delta > 0 && chapterIndex + 1 >= chapters.length) {
      await more();
      // Embedded chapters can cover the entire first API page.
      if (_valid &&
          current == _abort &&
          !moreFailed &&
          nextPage != null &&
          chapterIndex + 1 >= chapters.length) {
        await more();
      }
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
    notifyListeners();
    try {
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
      local = saved != null;
      final expected = unit.integer('pageCount');
      if (!local && expected > 0 && expected != resolved.pages.length) {
        throw const ContentFailure('invalid_page');
      }
      validateChapter(
        resolved,
        id: unit.id,
        local: local,
        license: item.license,
        now: DateTime.now(),
      );
      final savedPage = _history ? _tracking.position(item.id, unit.id) : 0;
      final page = savedPage.clamp(1, resolved.pages.length);
      index = page - 1;
      fraction = savedPage == page ? savedFraction(_box?.get(_key), page) : 0;
      final stored = _box?.get('$_key:marks');
      if (stored is List)
        marks = stored
            .whereType<int>()
            .where((i) => i > 0 && i <= resolved.pages.length)
            .toSet();
      _complete = false;
      _pending = null;
      _last = null;
      active = resolved;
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
    final snapshot = (page: index + 1, y: offset, done: atEnd);
    if (snapshot != _pending && _history) {
      _pending = snapshot;
      if (snapshot != _last)
        _save ??= Timer(const Duration(milliseconds: 650), flush);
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
    if (_last?.page != snapshot.page || _last?.done != snapshot.done) {
      unawaited(_progress(unit, snapshot.page, snapshot.done));
    }
    _last = snapshot;
  }

  Future<void> _progress(ContentUnit unit, int page, bool done) async {
    try {
      await _tracking.progress(
        item,
        unit,
        position: page,
        total: unit.pages.length,
        complete: done,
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
    _leave.complete();
    super.dispose();
  }
}
