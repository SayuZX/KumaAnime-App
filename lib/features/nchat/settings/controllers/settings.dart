import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';

import '../configuration/schema.dart';
import '../repositories/settings_repository.dart';

class NChatSettings extends ChangeNotifier {
  NChatSettings({
    SettingsRepository repository = const NovaSettingsRepository(),
  }) : _repository = repository;
  static final instance = NChatSettings();
  final SettingsRepository _repository;
  final _records = <String, SettingsRecord>{};
  final _pending = <String, SettingsDelta>{};
  final _device = <String, SettingsMap>{};
  final _effective = <String, SettingsMap>{};
  final _subscribers = <String, ValueNotifier<int>>{};
  final _syncActivity = ValueNotifier(false);
  ValueListenable<bool> get syncActivity => _syncActivity;
  final _sending = <String, Future<bool>>{};
  final _migrated = <String>{};
  final _muted = <String>{};
  StreamSubscription<Map<String, SettingsRecord>>? _subscription;
  Timer? _expiry, _retry;
  Box? _box;
  String? _owner;
  int _generation = 0;
  int _backoff = 1;
  Object? _watchError;
  Object? _saveError;
  Object? _cacheError;
  bool _syncRejected = false;
  bool get syncRejected => _syncRejected;
  Object? get syncError => _saveError ?? _watchError ?? _cacheError;
  bool get canRetry => _saveError == null && (_watchError != null || _cacheError != null);
  bool get waitingToSync => syncing && _retry != null;
  bool get loaded => _box != null;
  bool get syncing => _pending.isNotEmpty;
  String? get owner => _owner;
  String get _key => 'nchat_settings_v1:${_owner ?? 'guest'}';
  String _scope(String? room) => room == null ? 'account' : 'room_$room';
  Iterable<String> get rooms => _effective.keys
      .where((id) => id.startsWith('room_'))
      .map((id) => id.substring(5))
      .toList(growable: false);
  Set<String> get muted => Set.unmodifiable(_muted);
  bool isMuted(String room) {
    final until = number('muteUntil', room: room);
    return until == -1 || until > DateTime.now().millisecondsSinceEpoch;
  }

  ValueListenable<int> changes(String key) =>
      _subscribers.putIfAbsent(key, () => ValueNotifier(0));
  dynamic value(String key, {String? room}) =>
      (room == null ? null : _effective[_scope(room)]?[key]) ??
      _effective['account']?[key] ??
      PreferenceSchema.defaults[key];
  bool flag(String key, {String? room}) => value(key, room: room) == true;
  int number(String key, {String? room}) => value(key, room: room) as int? ?? 0;
  String text(String key, {String? room}) =>
      value(key, room: room) as String? ?? '';
  List<String> list(String key, {String? room}) =>
      (value(key, room: room) as List? ?? const []).cast<String>();
  bool overridden(String key, {String? room}) =>
      _effective[_scope(room)]?.containsKey(key) ?? false;

  void detach() {
    _generation++;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _retry?.cancel();
    _retry = null;
    _expiry?.cancel();
    _backoff = 1;
    _watchError = null;
    _cacheError = null;
    _saveError = null;
    _syncRejected = false;
    _owner = null;
    _box = null;
    _pending.clear();
    _records.clear();
    _effective.clear();
    _device.clear();
    _sending.clear();
    _migrated.clear();
    _muted.clear();
    _notify(_subscribers.keys.toSet());
  }

  void attach(Box box, String? uid) {
    if (identical(_box, box) && loaded && _owner == uid) return;
    if (loaded) detach();
    _owner = uid;
    _box = box;
    final stored = asSettings(box.get(_key));
    if (stored['version'] == PreferenceSchema.version) {
      for (final entry in asSettings(stored['records']).entries) {
        _records[entry.key] = SettingsRecord.from(entry.value);
      }
      for (final entry in asSettings(stored['pending']).entries) {
        _pending[entry.key] = SettingsDelta.from(entry.value);
      }
      for (final entry in asSettings(stored['device']).entries) {
        final perRoom = entry.key.startsWith('room_');
        _device[entry.key] = asSettings(entry.value)..removeWhere((key, value) =>
            (uid != null && !PreferenceSchema.device.contains(key)) ||
            !PreferenceSchema.accepts(key, value, perRoom));
      }
      _migrated.addAll(
        (stored['migrated'] as List? ?? const []).whereType<String>(),
      );
    }
    final scopes = {..._records.keys, ..._pending.keys, ..._device.keys};
    for (final id in scopes) {
      _resolve(id);
    }
    _updateMutes();
    _notify(_subscribers.keys.toSet());
    if (uid != null) {
      _watch(uid);
      _flush();
    }
    // Before v2, the device's avatar switch also controlled nameplates.
    // Seed only a missing account value, never overwrite another device's choice.
    final legacy = box.get('avatarDecorationPreferences');
    if (legacy is Map && legacy['version'] == null && legacy['showInChat'] is bool) {
      unawaited(migrate({'showNameplatesInChat': legacy['showInChat']}));
    }
    if (uid != null && legacy is Map && legacy['version'] == 2) {
      final patch = <String, dynamic>{};
      for (final entry in PreferenceSchema.decorationFields.entries) {
        final value = legacy[entry.key];
        if (value != null && PreferenceSchema.accepts(entry.value, value, false)) patch[entry.value] = value;
      }
      if (patch.isNotEmpty) unawaited(migrate(patch));
    }
  }

  void _watch(String uid) {
    final current = _generation;
    _subscription = _repository.watch(uid).listen(
      (incoming) {
        if (current != _generation) return;
        final changed = <String>{};
        var advanced = false;
        for (final entry in incoming.entries) {
          if (entry.value.revision <= (_records[entry.key]?.revision ?? 0)) {
            continue;
          }
          advanced = true;
          _records[entry.key] = entry.value;
          changed.addAll(_resolve(entry.key));
        }
        if (advanced) unawaited(_persist(cacheOnly: true));
        if (changed.isNotEmpty || _watchError != null) {
          _watchError = null;
          _notify(changed);
        }
        _flush();
      },
      onError: (Object error) {
        if (current != _generation) return;
        Logs.messages.log('Settings subscription: ${error.runtimeType}');
        _subscription = null;
        _watchError = error;
        notifyListeners();
      },
      cancelOnError: true,
    );
  }

  void _notify(Set<String> keys) {
    _syncActivity.value = syncing;
    if (keys.contains('muteUntil')) _updateMutes();
    for (final key in keys) {
      final value = _subscribers[key];
      if (value != null) value.value++;
    }
    notifyListeners();
  }

  void _updateMutes() {
    _expiry?.cancel();
    _muted.clear();
    int? next;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in _effective.entries) {
      if (!entry.key.startsWith('room_')) continue;
      final expiry = entry.value['muteUntil'];
      if (expiry is! int || (expiry != -1 && expiry <= now)) continue;
      _muted.add(entry.key.substring(5));
      if (expiry > 0 && (next == null || expiry < next)) next = expiry;
    }
    if (next != null)
      _expiry = Timer(
        Duration(milliseconds: next - now),
        () => _notify({'muteUntil'}),
      );
  }

  Set<String> _resolve(String scope) {
    final base = _records[scope]?.values ?? const <String, dynamic>{};
    final pending = _pending[scope];
    final after = <String, dynamic>{
      ...(pending?.apply(base) ?? base),
      ...?_device[scope],
    };
    final before = _effective[scope] ?? const <String, dynamic>{};
    if (after.isEmpty) {
      _effective.remove(scope);
    } else {
      _effective[scope] = after;
    }
    return {...before.keys, ...after.keys}
      ..removeWhere((k) => before[k] == after[k]);
  }

  Future<bool> _persist({bool cacheOnly = false}) async {
    final box = _box;
    final generation = _generation;
    if (box == null) return false;
    void failed(Object error) {
      if (generation != _generation) return;
      if (cacheOnly) {
        _cacheError = error;
        notifyListeners();
      } else {
        _saveError = error;
      }
    }
    try {
      await box.put(_key, {
        'version': PreferenceSchema.version,
        'migrated': _migrated.toList(),
        'records': _records.map((k, v) => MapEntry(k, v.encode())),
        'device': {..._device},
        'pending': _pending.map((k, v) => MapEntry(k, v.encode())),
      });
      if (generation != _generation) return false;
      if (_cacheError != null) {
        _cacheError = null;
        notifyListeners();
      }
      return true;
    } on HiveError catch (e) {
      failed(e);
      Logs.messages.log('Settings cache: ${e.runtimeType}');
    } on IOException catch (e) {
      failed(e);
      Logs.messages.log('Settings storage: ${e.runtimeType}');
    }
    return false;
  }

  /// A registration checkpoint requires a confirmed account revision, not
  /// just an optimistic local edit that may later be rejected or rolled back.
  Future<SettingsRecord?> registrationPrivacy(
    String uid,
    SettingsDelta changes,
  ) async {
    const scope = 'account';
    final generation = _generation;
    bool current() => generation == _generation && uid == _owner && loaded;
    bool invalid(MapEntry<String, dynamic> e) =>
        PreferenceSchema.device.contains(e.key) ||
        !PreferenceSchema.accepts(e.key, e.value, false);
    if (!current() ||
        changes.deviceBefore.isNotEmpty ||
        changes.seed.entries.any(invalid) ||
        changes.patch.entries.any(invalid)) {
      return null;
    }
    if (_pending.containsKey(scope) && !await _send(scope)) return null;
    if (!current() || _pending.containsKey(scope)) return null;
    final result = await _repository.commit(uid, scope, changes);
    if (!current()) return null;
    if (result.revision >= (_records[scope]?.revision ?? 0)) {
      _records[scope] = result;
      final changed = _resolve(scope);
      if (changed.isNotEmpty) _notify(changed);
      if (!await _persist()) return null;
    }
    if (!current() || _pending.containsKey(scope)) return null;
    return _records[scope];
  }

  Future<bool> migrate(SettingsMap patch, {String? room}) async {
    final scope = _scope(room);
    final seed = {
      for (final e in patch.entries)
        if (!_migrated.contains('$scope:${e.key}') &&
            !overridden(e.key, room: room))
          e.key: e.value,
    };
    if (seed.isEmpty) return true;
    return _change(seed, room, migration: true);
  }

  Future<bool> update(SettingsMap patch, {String? room}) =>
      _change(patch, room);
  Future<bool> reset(Iterable<String> keys, {String? room}) => update({
    for (final key in keys)
      if (overridden(key, room: room)) key: null,
  }, room: room);
  Future<bool> _change(
    SettingsMap patch,
    String? room, {
    bool migration = false,
  }) async {
    if (!loaded ||
        room?.isEmpty == true ||
        room?.contains('/') == true ||
        patch.entries.any(
          (e) => !PreferenceSchema.accepts(e.key, e.value, room != null),
        ))
      return false;
    if (patch.isEmpty) return true;
    final generation = _generation;
    _saveError = null;
    _syncRejected = false;
    final scope = _scope(room);
    final oldPending = _pending[scope];
    final oldDevice = _device[scope];
    final local = {...?_device[scope]};
    final remote = <String, dynamic>{};
    final marked = <String>[];
    for (final entry in patch.entries) {
      if (_owner == null || PreferenceSchema.device.contains(entry.key)) {
        if (entry.value == null) {
          local.remove(entry.key);
        } else {
          local[entry.key] = entry.value;
        }
      } else {
        remote[entry.key] = entry.value;
      }
      if (migration) {
        final key = '$scope:${entry.key}';
        _migrated.add(key);
        marked.add(key);
      }
    }
    _device[scope] = local;
    if (remote.isNotEmpty) {
      if (remote['quietHours'] != null ||
          remote['quietStart'] != null ||
          remote['quietEnd'] != null)
        remote['timezoneOffset'] = DateTime.now().timeZoneOffset.inMinutes;
      _pending[scope] = (oldPending ?? SettingsDelta({})).plus(
        remote,
        _effective[scope] ?? {},
        migration: migration,
        localBefore: {
          for (final key in patch.keys)
            if (PreferenceSchema.device.contains(key)) key: oldDevice?[key],
        },
      );
    } else if (oldPending != null && oldPending.deviceBefore.keys.any(patch.containsKey)) {
      _pending[scope] = SettingsDelta(
        oldPending.patch,
        seed: oldPending.seed,
        previous: oldPending.previous,
        deviceBefore: {...oldPending.deviceBefore}..removeWhere((key, _) => patch.containsKey(key)),
      );
    }
    _notify(_resolve(scope));
    final ok = await _persist();
    if (generation != _generation) return false;
    if (!ok) {
      if (identical(_device[scope], local)) {
        _migrated.removeAll(marked);
        if (oldDevice == null) {
          _device.remove(scope);
        } else {
          _device[scope] = oldDevice;
        }
        if (oldPending == null) {
          _pending.remove(scope);
        } else {
          _pending[scope] = oldPending;
        }
        _notify(_resolve(scope));
      }
      return false;
    }
    if (remote.isEmpty || migration || _retry != null) {
      _flush();
      return true;
    }
    return _send(scope);
  }

  void resume() {
    if (!loaded) return;
    final uid = _owner;
    if (uid != null && _subscription == null) _watch(uid);
    if (_cacheError != null) unawaited(_persist(cacheOnly: true));
    _retry?.cancel();
    _retry = null;
    _flush();
    _notify({'muteUntil'});
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    if (flag('quietHours') && number('timezoneOffset') != offset) {
      unawaited(update({'timezoneOffset': offset}));
    }
    for (final room in rooms) {
      if (flag('quietHours', room: room) &&
          (overridden('timezoneOffset', room: room) ||
              overridden('quietHours', room: room)) &&
          number('timezoneOffset', room: room) != offset) {
        unawaited(update({'timezoneOffset': offset}, room: room));
      }
    }
  }

  void _flush() {
    if (_retry != null || _owner == null) return;
    for (final scope in _pending.keys.toList()) {
      if (_sending.length >= 4) break;
      if (!_sending.containsKey(scope)) unawaited(_send(scope));
    }
  }

  Future<bool> _send(String scope) {
    final uid = _owner;
    if (uid == null || !_pending.containsKey(scope)) return Future.value(true);
    final generation = _generation;
    return _sending.putIfAbsent(scope, () => Future.microtask(
      () => _drain(scope, uid, generation),
    ));
  }

  Future<bool> _drain(String scope, String uid, int generation) async {
    var ok = true;
    try {
      while (generation == _generation && _pending.containsKey(scope)) {
        final pending = _pending[scope]!;
        var rejected = false;
        try {
          final result = await _repository.commit(uid, scope, pending);
          if (generation != _generation) return false;
          if (result.revision >= (_records[scope]?.revision ?? 0))
            _records[scope] = result;
          _backoff = 1;
        } on FirebaseException catch (error) {
          if (generation != _generation) return false;
          if (const {
            'unavailable',
            'deadline-exceeded',
            'resource-exhausted',
            'aborted',
            'internal',
            'network-request-failed',
          }.contains(error.code)) {
            _retry ??= Timer(Duration(seconds: _backoff), () {
              _retry = null;
              _flush();
            });
            _backoff = (_backoff * 2).clamp(1, 60);
            break;
          }
          Logs.messages.log('Settings not saved: ${error.code}');
          _saveError = error;
          _syncRejected = true;
          rejected = true;
          ok = false;
        }
        if (identical(_pending[scope], pending)) {
          _pending.remove(scope);
          if (rejected && pending.deviceBefore.isNotEmpty) {
            _device[scope] = {...?_device[scope], ...pending.deviceBefore}
              ..removeWhere((_, value) => value == null);
          }
        }
        final changed = _resolve(scope);
        _notify(changed);
        await _persist(cacheOnly: true);
      }
    } finally {
      if (generation == _generation) {
        _sending.remove(scope);
        if (waitingToSync) notifyListeners();
        _flush();
      }
    }
    return generation == _generation && ok;
  }

  @override
  void dispose() {
    detach();
    _syncActivity.dispose();
    for (final notifier in _subscribers.values) {
      notifier.dispose();
    }
    super.dispose();
  }
}
