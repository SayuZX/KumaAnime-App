import 'package:kumaanime/core/database/nova_store.dart';

import '../appearance/appearance_config.dart';
import '../configuration/schema.dart';

typedef SettingsMap = Map<String, dynamic>;

SettingsMap asSettings(Object? data) =>
    data is Map ? Map<String, dynamic>.from(data) : {};

class SettingsRecord {
  const SettingsRecord(this.revision, this.values);
  final int revision;
  final SettingsMap values;
  static const empty = SettingsRecord(0, {});
  factory SettingsRecord.from(Object? raw) {
    if (raw is! Map || raw['version'] != PreferenceSchema.version) return empty;
    final values = asSettings(raw['values']);
    values.removeWhere(
      (key, value) =>
          PreferenceSchema.device.contains(key) ||
          (!PreferenceSchema.accepts(key, value, false) &&
              !PreferenceSchema.accepts(key, value, true)),
    );
    final revision = raw['revision'];
    return revision is int && revision >= 0 ? SettingsRecord(revision, values) : empty;
  }
  SettingsMap encode() => {
    'version': PreferenceSchema.version,
    'revision': revision,
    'values': values,
  };
}

/// Uncommitted deltas, not whole stale documents, survive a reconnect. Legacy
/// imports only fill keys which have never been configured remotely.
class SettingsDelta {
  SettingsDelta(
    this.patch, {
    this.seed = const {},
    this.previous = const {},
    this.deviceBefore = const {},
  });
  final SettingsMap patch, seed, previous, deviceBefore;
  factory SettingsDelta.from(Object? raw) {
    final map = asSettings(raw);
    return SettingsDelta(
      asSettings(map['patch']),
      seed: asSettings(map['seed']),
      previous: asSettings(map['previous']),
      deviceBefore: asSettings(map['deviceBefore']),
    );
  }
  SettingsMap encode() => {
    'patch': patch,
    'seed': seed,
    'previous': previous,
    if (deviceBefore.isNotEmpty) 'deviceBefore': deviceBefore,
  };
  SettingsDelta plus(
    SettingsMap changes,
    SettingsMap current, {
    required bool migration,
    SettingsMap localBefore = const {},
  }) {
    final original = {...previous};
    if (!migration && changes.containsKey('appearance')) {
      original.putIfAbsent('appearance', () => current['appearance'] ?? '');
    }
    for (final key in changes.keys) {
      if (!migration &&
          changes[key] is List &&
          key != 'folders' &&
          !original.containsKey(key))
        original[key] = current[key] ?? const [];
    }
    return SettingsDelta(
      migration ? patch : {...patch, ...changes},
      seed: migration ? {...seed, ...changes} : seed,
      previous: original,
      deviceBefore: {...localBefore, ...deviceBefore},
    );
  }

  SettingsMap resolve(SettingsMap remote) {
    final changes = {
      for (final entry in seed.entries)
        if (!remote.containsKey(entry.key)) entry.key: entry.value,
      ...patch,
    };
    for (final entry in previous.entries) {
      final key = entry.key, desired = changes[key], actual = remote[key];
      if (key == 'appearance' && actual != entry.value) {
        final before = AppearanceConfig.stored(entry.value as String);
        final edited = AppearanceConfig.stored(desired as String? ?? '');
        final merged = {...AppearanceConfig.stored(actual as String? ?? '')};
        for (final field in {...before.keys, ...edited.keys}) {
          if (before[field] == edited[field]) continue;
          if (edited[field] case final value?) {
            merged[field] = value;
          } else {
            merged.remove(field);
          }
        }
        changes[key] = merged.isEmpty ? null : AppearanceConfig.encode(merged);
        continue;
      }
      if (desired is! List) continue;
      final before = (entry.value as List).toSet();
      final present = (actual as List? ?? const []).toSet();
      // Honour explicit local reorder, but do not drop a remote addition or
      // resurrect an item that another client removed in the meantime.
      changes[key] = <dynamic>{
        ...desired.where((id) => !before.contains(id) || present.contains(id)),
        ...present.where((id) => !before.contains(id)),
      }.toList();
    }
    // A simultaneous deny must never be undone by a stale allow list.
    if (changes.containsKey('alwaysAllow') || changes.containsKey('neverAllow')) {
      final effective = {...remote, ...changes};
      final denied = (effective['neverAllow'] as List? ?? const []).toSet();
      final allowed = effective['alwaysAllow'] as List?;
      if (allowed != null && allowed.any(denied.contains)) {
        changes['alwaysAllow'] = allowed.where((id) => !denied.contains(id)).toList();
      }
    }
    final watermark = remote['callHistoryReadThrough'];
    final requested = changes['callHistoryReadThrough'];
    if (watermark is int && requested is int && watermark > requested)
      changes['callHistoryReadThrough'] = watermark;
    final read = changes['readMissedCalls'];
    if (read is List && read.length > 100)
      changes['readMissedCalls'] = read.take(100).toList();
    return changes;
  }

  SettingsMap apply(SettingsMap remote) =>
      {...remote, ...resolve(remote)}..removeWhere((_, value) => value == null);
}

abstract interface class SettingsRepository {
  Stream<Map<String, SettingsRecord>> watch(String uid);
  Future<SettingsRecord> commit(String uid, String scope, SettingsDelta delta);
}

class NovaSettingsRepository implements SettingsRepository {
  const NovaSettingsRepository();
  NovaCollection _collection(String uid) {
    final store = NovaStore.instance;
    if (store.currentUid != uid)
      throw FirebaseException(plugin: 'nchat', code: 'unauthenticated');
    return store.collection('users').doc(uid).collection('nchatSettings');
  }

  @override
  Stream<Map<String, SettingsRecord>> watch(String uid) async* {
    await for (final page in _collection(uid).snapshots(serverOnly: true)) {
      yield {
        for (final change in page.docChanges)
          change.doc.id: SettingsRecord.from(change.doc.data()),
      };
    }
  }
  @override
  Future<SettingsRecord> commit(String uid, String scope, SettingsDelta delta) {
    final ref = _collection(uid).doc(scope);
    return NovaStore.instance.runTransaction((tx) async {
      final doc = await tx.get(ref);
      final current = SettingsRecord.from(doc.data());
      final patch = delta.resolve(current.values);
      if (patch.isEmpty) return current;
      final next = SettingsRecord(
        current.revision + 1,
        {...current.values, ...patch}..removeWhere((_, value) => value == null),
      );
      tx.set(ref, {
        'version': PreferenceSchema.version,
        'revision': next.revision,
        'values': patch,
      });
      return next;
    });
  }
}
