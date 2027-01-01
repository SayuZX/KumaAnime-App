import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/settings/configuration/schema.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import '../../avatar_decoration/services/decoration_service.dart';
import '../models/cosmetic_item.dart';
import '../repositories/decoration_repository.dart';
import '../services/cosmetic_cdn_service.dart';

class DecorationController extends ChangeNotifier {
  DecorationController(this._service)
    : selections = DecorationSelections(_service),
      settings = ValueNotifier(_service.readPreferences()) {
    SocialService.instance.profileNotifier.addListener(_syncSession);
    _preferenceChanges.addListener(_readAccountPreferences);
    _syncSession();
  }

  static final _shared = DecorationController(DecorationService());
  @visibleForTesting
  static DecorationController? testController;
  static DecorationController get instance => testController ?? _shared;
  final DecorationService _service;
  final _account = NChatSettings.instance;
  static const _keys = PreferenceSchema.decorationFields;
  late final _preferenceChanges = Listenable.merge([
    for (final key in _keys.values) _account.changes(key),
  ]);
  bool get _linked => _session?.member == true && _account.owner == _session?.uid;

  void _readAccountPreferences() {
    final next = _linked
        ? DecorationPreferences.fromMap({
            for (final field in _keys.entries) field.key: _account.value(field.value),
          })
        : _service.readPreferences();
    if (mapEquals(preferences.toMap(), next.toMap())) return;
    settings.value = next;
    notifyListeners();
  }
  final DecorationSelections selections;
  final ValueNotifier<DecorationPreferences> settings;
  DecorationPreferences get preferences => settings.value;
  final allowLegacyWraith = ValueNotifier(true);
  final _pickerSubscriptions = <StreamSubscription>[];
  StreamSubscription? _config;
  ValueListenable<String?>? _own;
  ValueListenable<String?>? _effect;
  ValueListenable<String?>? _plate;
  final cdn = NovaCosmeticCdnService.instance;
  String get selectedEffectId => _effect?.value ?? 'none';
  String get selectedNameplateId => _plate?.value ?? 'none';
  String selected(DecorationSlot slot) => switch (slot) {
    DecorationSlot.avatar => selectedId,
    DecorationSlot.effect => selectedEffectId,
    DecorationSlot.nameplate => selectedNameplateId,
  };
  DecorationSession? _session;
  int _open = 0, _generation = 0, _request = 0;
  Timer? _refreshTimer;
  Map<String, DecorationGrant> _access = const {};
  Set<String> _favorites = const {};
  Set<String> get favorites => _favorites;
  final _repository = DecorationRepository();
  Map<String, CosmeticItem>? _catalogSnapshot;
  List<DecorationProduct>? _builtIn;
  List<DecorationProduct> _items = const [];
  Map<String, DecorationProduct>? _byId;
  final _groups = <DecorationSlot, List<List<DecorationProduct>>>{};

  List<DecorationProduct> get items => _items;
  set items(List<DecorationProduct> value) {
    _catalogSnapshot = null;
    _items = value;
    _byId = null;
    _groups.clear();
  }

  DecorationProduct? productFor(DecorationSlot slot, String id) {
    if (id == 'none') return null;
    final index = _byId ??= {for (final item in items) item.id: item};
    final item = index[id];
    return item?.slot == slot ? item : null;
  }

  List<List<DecorationProduct>> groupsFor(
    DecorationSlot slot, {
    DecorationFilter filter = DecorationFilter.all,
    String? collection,
    String query = '',
    String? draftId,
  }) {
    // Only unfiltered groups are independent of grants, favorites and drafts.
    final unfiltered =
        filter == DecorationFilter.all && collection == null && query.isEmpty;
    if (unfiltered) {
      final cached = _groups[slot];
      if (cached != null) return cached;
    }
    final grouped = <String, List<DecorationProduct>>{};
    for (final item in items) {
      if (item.slot != slot) continue;
      final title = item.collectionTitle;
      if (collection != null && title != collection) continue;
      if (!item.matches(query)) continue;
      if (filter != DecorationFilter.all &&
          !status(item, draftId: draftId).matches(filter)) {
        continue;
      }
      (grouped[title] ??= []).add(item);
    }
    final groups = grouped.values.toList(growable: false);
    if (unfiltered) _groups[slot] = groups;
    return groups;
  }

  DecorationStatus status(DecorationProduct item, {String? draftId}) {
    final grant = _access[item.id];
    return DecorationStatus(
      equipped: (draftId ?? selected(item.slot)) == item.id,
      allowed: grant?.allowed == true,
      kind: grant?.kind ?? 'unknown',
      favorite: favorites.contains(item.id),
    );
  }

  bool loading = false, saving = false;
  String? error;

  String get selectedId {
    final chosen = _own?.value;
    if (chosen != null) return chosen;
    return allowLegacyWraith.value &&
            SocialService.instance.profile.avatarDecorationId == 'wraith'
        ? 'wraith'
        : 'none';
  }

  bool canApply(String id) =>
      _session?.member == true &&
      error == null &&
      !loading &&
      (id == 'none' || _access[id]?.allowed == true);
  String accessKind(String id) => _access[id]?.kind ?? 'unknown';

  void _syncSession() {
    final next = _service.session;
    if (_session == next) return;
    _generation++;
    _stopPicker();
    _config?.cancel();
    _own?.removeListener(notifyListeners);
    _effect?.removeListener(notifyListeners);
    _plate?.removeListener(notifyListeners);
    final oldUid = _session?.uid;
    if (oldUid != null) _releaseOwn(oldUid);
    _session = next;
    final uid = next.uid;
    selections.bind(uid);
    _own = uid == null ? null : selections.retain(uid);
    _own?.addListener(notifyListeners);
    _effect = uid == null
        ? null
        : selections.retain(uid, slot: DecorationSlot.effect);
    _effect?.addListener(notifyListeners);
    _plate = uid == null
        ? null
        : selections.retain(uid, slot: DecorationSlot.nameplate);
    _plate?.addListener(notifyListeners);
    _readAccountPreferences();
    cdn.configure(_service.cachedCatalogConfig());
    saving = false;
    _favorites = uid == null ? _service.localFavorites() : const {};
    allowLegacyWraith.value = uid == null;
    if (uid != null) {
      _config = _service.config().listen((data) {
        cdn.configure(data);
        unawaited(_service.rememberCatalogConfig(data));
        if (cdn.configured) unawaited(cdn.refresh());
        final items = data?['items'] as Map?;
        final wraith = items?['wraith'] as Map?;
        allowLegacyWraith.value =
            data?['enabled'] != false &&
            wraith?['enabled'] != false &&
            (wraith?['access'] ?? 'free') == 'free' &&
            wraith?['startAt'] == null &&
            wraith?['endAt'] == null;
        _invalidate();
      }, onError: _watchError);
    }
    if (_open > 0) _startPicker();
    notifyListeners();
  }

  void openPicker() {
    if (++_open == 1) _startPicker();
  }

  void closePicker() {
    if (--_open == 0) _stopPicker();
  }

  void _startPicker() {
    cdn.catalog.addListener(_catalogChanged);
    final uid = _session!.uid;
    if (uid != null) {
      _pickerSubscriptions.add(
        _service.favorites(uid).listen((ids) {
          _favorites = ids;
          notifyListeners();
        }, onError: _watchError),
      );
      if (_session!.member) {
        for (final collection in [
          'entitlements',
          'billing_avatar_memberships',
        ]) {
          _pickerSubscriptions.add(
            _service
                .accessChanges('$collection/$uid')
                .listen((_) => _invalidate(), onError: _watchError),
          );
        }
        var owned = SocialService.instance.ownedCosmetics;
        void changed() {
          final next = SocialService.instance.ownedCosmetics;
          if (setEquals(next, owned)) return;
          owned = next;
          _invalidate();
        }

        _ownershipChanged = changed;
        SocialService.instance.profileNotifier.addListener(changed);
      }
    }
    loading = true;
    scheduleMicrotask(() {
      if (_open > 0) unawaited(refresh());
    });
  }

  VoidCallback? _ownershipChanged;

  void _stopPicker() {
    cdn.catalog.removeListener(_catalogChanged);
    if (_ownershipChanged != null) {
      SocialService.instance.profileNotifier.removeListener(_ownershipChanged!);
      _ownershipChanged = null;
    }
    for (final sub in _pickerSubscriptions) {
      sub.cancel();
    }
    _pickerSubscriptions.clear();
    _request++;
    _refreshTimer?.cancel();
    _access = const {};
    error = null;
  }

  void _watchError(Object error) {
    debugPrint('Decoration subscription: ${error.runtimeType}');
    _invalidate();
  }

  void _invalidate() {
    if (_open == 0) return;
    _request++;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 150), refresh);
  }

  void _catalogChanged() {
    final builtIn = _builtIn;
    if (_open == 0 || builtIn == null || identical(_catalogSnapshot, cdn.catalog.value)) return;
    _mergeCatalog(builtIn);
    notifyListeners();
  }

  void _mergeCatalog(List<DecorationProduct> builtIn) {
    final remote = cdn.catalog.value;
    if (identical(_catalogSnapshot, remote)) return;
    items = _repository.merge(builtIn, remote);
    _catalogSnapshot = remote;
  }

  Future<void> refresh() async {
    final request = ++_request;
    _refreshTimer?.cancel();
    loading = true;
    error = null;
    notifyListeners();
    try {
      final catalog = await _repository.catalog();
      if (request != _request) return;
      _builtIn = catalog;
      if (cdn.configured) {
        _mergeCatalog(catalog);
        notifyListeners();
        await cdn.refresh(force: cdn.failed);
      }
      if (request != _request) return;
      _mergeCatalog(catalog);
      if (!_session!.member) {
        error = 'sign_in_required';
        return;
      }
      notifyListeners();
      final response = await _service.access(_session!.uid!);
      if (request != _request) return;
      _access = response.access;
      final delay = response.refreshIn;
      if (delay != null) _refreshTimer = Timer(delay, refresh);
    } catch (failure) {
      if (request != _request) return;
      _access = const {};
      error = 'unavailable';
      debugPrint('Decoration catalog: ${failure.runtimeType}');
    } finally {
      if (request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> apply(String id, {DecorationSlot slot = DecorationSlot.avatar}) {
    final choice = activeDecorationId(id);
    return _save(choice, (uid) => _service.apply(uid, choice, slot));
  }

  Future<void> reset() => _save('none', _service.reset);

  Future<void> _save(String id, Future<void> Function(String) write) async {
    if (saving || !canApply(id)) throw Exception('decoration_locked');
    final generation = _generation;
    saving = true;
    notifyListeners();
    try {
      await write(_session!.uid!);
      if (generation != _generation) throw Exception('account_changed');
      // The public snapshot, not the response order of concurrent devices,
      // is authoritative for every mounted avatar, including this account.
    } on Exception {
      if (generation == _generation) _invalidate();
      rethrow;
    } finally {
      if (generation == _generation) {
        saving = false;
        notifyListeners();
      }
    }
  }

  Future<void> toggleFavorite(String id) async {
    final uid = _session?.uid;
    final add = !_favorites.contains(id);
    if (uid != null) {
      await _service.favorite(uid, id, add);
    } else {
      final local = {..._favorites};
      if (add) {
        local.add(id);
      } else {
        local.remove(id);
      }
      await _service.saveLocalFavorites(local);
      if (_session?.uid == null) {
        _favorites = local;
        notifyListeners();
      }
    }
  }

  Future<void> updatePreferences(DecorationPreferences next) async {
    final previous = preferences;
    if (_linked) {
      final before = previous.toMap(), after = next.toMap();
      final changes = {
        for (final field in _keys.entries)
          if (before[field.key] != after[field.key]) field.value: after[field.key],
      };
      if (!await _account.update(changes)) throw Exception('preference_sync_failed');
      return;
    }
    settings.value = next;
    notifyListeners();
    try {
      await _service.savePreferences(next);
    } on Exception {
      if (identical(next, preferences)) {
        settings.value = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  void _releaseOwn(String uid) {
    if (_own != null) selections.release(uid);
    if (_effect != null) selections.release(uid);
    if (_plate != null) selections.release(uid);
  }

  @override
  void dispose() {
    SocialService.instance.profileNotifier.removeListener(_syncSession);
    _preferenceChanges.removeListener(_readAccountPreferences);
    _open = 0;
    _generation++;
    _stopPicker();
    _config?.cancel();
    _own?.removeListener(notifyListeners);
    _effect?.removeListener(notifyListeners);
    _plate?.removeListener(notifyListeners);
    final uid = _session?.uid;
    if (uid != null) _releaseOwn(uid);
    settings.dispose();
    allowLegacyWraith.dispose();
    super.dispose();
  }
}
