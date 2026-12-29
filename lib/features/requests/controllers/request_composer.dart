import 'dart:async';

import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/animeRequestService.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/features/requests/request_input.dart';

enum _Lookup { idle, searching, results, failed, manual, enriching, incomplete }

class RequestComposer extends ChangeNotifier {
  RequestComposer({
    required this.service,
    required this.catalogFor,
    this.original,
    RequestCategory? initialCategory,
  }) : owner = original?.requesterId ?? service.uid,
       category =
           original?.category ?? initialCategory ?? RequestCategory.anime,
       priority = original?.priority ?? RequestPriority.normal,
       release = original?.releaseStatus ?? '',
       expanded = original != null;

  final AnimeRequestService service;
  final RequestCatalog Function(RequestCategory) catalogFor;
  final ContentRequest? original;
  final String? owner;
  final _manual = <RequestInput>{};
  late final _fields = {
    for (final input in RequestInput.values)
      input: TextEditingController(
        text: original == null ? '' : input.value(original!),
      ),
  };
  RequestCategory category;
  late RequestContentType type =
      original?.type ?? RequestContentType.defaultFor(category);
  RequestPriority priority;
  String release;
  bool expanded;
  bool _customRelease = false;
  bool _customType = false;
  bool _saving = false;
  String? _duplicate;
  Timer? _debounce;
  int _revision = 0;
  bool _disposed = false;
  _Lookup _lookup = _Lookup.idle;
  List<RequestSuggestion> _suggestions = const [];
  RequestSuggestion? _picked;
  bool _exactOrEmpty = false;

  bool get saving => _saving;
  String? get duplicate => _duplicate;
  bool get currentOwner => owner != null && service.uid == owner;
  RequestCatalog get catalog => catalogFor(category);
  RequestSuggestion? get picked => _picked;
  List<RequestSuggestion> get suggestions => _suggestions;
  bool get searching => _lookup == _Lookup.searching;
  bool get searchFailed => _lookup == _Lookup.failed;
  bool get enriching => _lookup == _Lookup.enriching;
  bool get incomplete => _lookup == _Lookup.incomplete;
  bool get showResults =>
      searching || searchFailed || _lookup == _Lookup.results;

  TextEditingController field(RequestInput input) => _fields[input]!;
  String _text(RequestInput input) => field(input).text.trim();
  String get _title => _text(RequestInput.title);

  bool get showPreview =>
      !showResults &&
      _title.isNotEmpty &&
      (_picked != null ||
          original != null ||
          _text(RequestInput.poster).isNotEmpty ||
          _text(RequestInput.synopsis).isNotEmpty);

  bool get checkAvailability {
    if (searching || enriching || searchFailed) return false;
    final title = _title;
    if (!RequestLimits.validTitleLength(title)) return false;
    return _picked != null ||
        original?.title == title ||
        _lookup == _Lookup.manual ||
        _exactOrEmpty;
  }

  ContentRequest draft({bool submit = false}) => ContentRequest(
    id: original?.id ?? '',
    requesterId: owner ?? '',
    category: category,
    type: type,
    title: _title,
    altTitle: _text(RequestInput.altTitle),
    poster: _text(RequestInput.poster),
    count: int.tryParse(_text(RequestInput.count)) ?? 0,
    year: int.tryParse(_text(RequestInput.year)) ?? 0,
    genre: _text(RequestInput.genre),
    creator: _text(RequestInput.creator),
    synopsis: _text(RequestInput.synopsis),
    releaseStatus: release,
    reason: submit ? _text(RequestInput.reason) : '',
    notes: submit ? _text(RequestInput.notes) : '',
    priority: priority,
  );

  void _invalidate() {
    _debounce?.cancel();
    _revision++;
    _lookup = _Lookup.idle;
    _suggestions = const [];
    _exactOrEmpty = false;
    _duplicate = null;
  }

  void _fill(ContentRequest? data, {bool reset = false}) {
    if (reset) {
      _manual.clear();
      _customType = _customRelease = false;
    }
    for (final input in RequestInput.values) {
      if (!input.metadata || _manual.contains(input)) continue;
      final value = data == null ? '' : input.value(data);
      final controller = field(input);
      if (controller.text != value) controller.text = value;
    }
    if (!_customType) {
      type = data?.type ?? RequestContentType.defaultFor(category);
    }
    if (!_customRelease) release = data?.releaseStatus ?? '';
  }

  void changeCategory(RequestCategory? value) {
    if (value == null || value == category) return;
    _invalidate();
    category = value;
    _picked = null;
    _fill(null, reset: true);
    _queueSearch();
  }

  void changeField(RequestInput input) {
    if (input.metadata) {
      _manual.add(input);
      if (input != RequestInput.altTitle) notifyListeners();
      return;
    }
    if (input != RequestInput.title) return;
    _invalidate();
    if (_picked != null || _title.isEmpty) {
      _picked = null;
      _fill(null);
    }
    _queueSearch();
  }

  void changePriority(RequestPriority value) {
    if (value == priority) return;
    priority = value;
    notifyListeners();
  }

  void changeType(RequestContentType value) {
    type = value;
    _customType = true;
    notifyListeners();
  }

  void toggleRelease(String value) {
    release = release == value ? '' : value;
    _customRelease = true;
    notifyListeners();
  }

  void setExpanded(bool value) {
    if (expanded == value) return;
    expanded = value;
    notifyListeners();
  }

  void _queueSearch() {
    if (RequestLimits.validTitleLength(_title)) {
      _debounce = Timer(
        Duration(milliseconds: category == RequestCategory.music ? 850 : 500),
        search,
      );
    }
    notifyListeners();
  }

  Future<void> _checkDuplicate(int revision) async {
    if (!currentOwner || !RequestLimits.validTitleLength(_title)) return;
    try {
      final id = await service.duplicate(category, _title);
      if (revision != _revision ||
          !currentOwner ||
          id == null ||
          id == original?.id)
        return;
      _duplicate = id;
      notifyListeners();
    } on FormatException {
      // Session changed during the lookup. Never show it to another account.
      if (currentOwner) rethrow;
    } on NovaMemberException {
      // A server-side title reservation still serializes submissions if lookup fails.
      return;
    }
  }

  Future<void> search() async {
    final title = _title;
    if (_saving || !RequestLimits.validTitleLength(title)) return;
    _invalidate();
    final revision = _revision;
    _lookup = _Lookup.searching;
    notifyListeners();
    unawaited(_checkDuplicate(revision));
    try {
      final results = await catalog.search(category, title);
      if (revision != _revision) return;
      _suggestions = results;
      _exactOrEmpty = results.isEmpty || results.any((s) => s.hasTitle(title));
      _lookup = _Lookup.results;
    } catch (_) {
      if (revision != _revision) return;
      _lookup = _Lookup.failed;
    }
    notifyListeners();
  }

  Future<void> pick(RequestSuggestion item, {bool retry = false}) async {
    _invalidate();
    final revision = _revision;
    _picked = item;
    if (!retry) {
      field(RequestInput.title).text = item.content.title;
      _fill(item.content, reset: true);
    }
    _lookup = _Lookup.enriching;
    notifyListeners();
    unawaited(_checkDuplicate(revision));
    try {
      final full = await catalog.enrich(item);
      if (revision != _revision) return;
      _picked = full;
      _fill(full.content);
      _lookup = _Lookup.idle;
    } catch (_) {
      if (revision != _revision) return;
      _lookup = _Lookup.incomplete;
      expanded = true;
    }
    notifyListeners();
  }

  void enterManually() {
    _invalidate();
    _lookup = _Lookup.manual;
    expanded = true;
    unawaited(_checkDuplicate(_revision));
    if (_picked != null) {
      _picked = null;
      _fill(null);
    }
    notifyListeners();
  }

  Future<String> save(ContentRequest request) async {
    _invalidate();
    _saving = true;
    notifyListeners();
    try {
      return await service.save(request);
    } on NovaMemberException catch (error) {
      if (error case NovaMemberException(
        code: 'already-exists',
        details: {'id': String id},
      )) {
        _duplicate = id;
      }
      rethrow;
    } finally {
      _saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  void clearDuplicate() {
    _duplicate = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _revision++;
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }
}
