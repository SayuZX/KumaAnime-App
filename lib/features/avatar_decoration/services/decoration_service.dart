import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/socialService.dart';

import '../models/decoration_model.dart';

typedef DecorationGrant = ({String kind, bool allowed});
typedef DecorationAccess = ({
  Map<String, DecorationGrant> access,
  Duration? refreshIn,
});
typedef DecorationSession = ({String? uid, bool member});
typedef DecorationSelection = ({String id, DateTime? until});
typedef DecorationSnapshot = ({
  DecorationSelection avatar,
  DecorationSelection? effect,
  DecorationSelection? nameplate,
});

class DecorationService {
  DecorationSession get session {
    final social = SocialService.instance;
    if (!social.isReady || !social.isOnline || !FirebaseBootstrap.initialized) {
      return (uid: null, member: false);
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || social.uid != user.uid)
      return (uid: null, member: false);
    return (uid: user.uid, member: !user.isAnonymous);
  }

  Box? get _box => Hive.isBoxOpen(HiveBox.kumaanime.boxName)
      ? Hive.box(HiveBox.kumaanime.boxName)
      : null;
  DecorationPreferences readPreferences() => DecorationPreferences.fromMap(
    _box?.get('avatarDecorationPreferences') as Map? ?? const {},
  );

  Set<String> _favorites(List? ids) => (ids ?? const [])
      .whereType<String>()
      .where((id) => activeDecorationId(id) != 'none')
      .toSet();

  Set<String> localFavorites() =>
      _favorites(_box?.get('avatarDecorationFavorites') as List?);

  Future<void> saveLocalFavorites(Set<String> ids) async {
    final box = _box ?? await Hive.openBox(HiveBox.kumaanime.boxName);
    await box.put('avatarDecorationFavorites', ids.toList(growable: false));
  }

  Future<void> savePreferences(DecorationPreferences preferences) async {
    final box = _box ?? await Hive.openBox(HiveBox.kumaanime.boxName);
    await box.put('avatarDecorationPreferences', preferences.toMap());
  }

  Map<String, dynamic>? cachedCatalogConfig() {
    final config = _box?.get('cosmeticCatalogV31');
    return config is Map ? Map<String, dynamic>.from(config) : null;
  }

  Future<void> rememberCatalogConfig(Map<String, dynamic>? config) async {
    final box = _box;
    if (box == null) return;
    final url = config?['cdnBaseUrl'];
    final pin = config?['originalsSha256'];
    final legacy = config?['catalogSha256'];
    try {
      if (config?['enabled'] == false) {
        await box.put('cosmeticCatalogV31', {'enabled': false});
      } else if ((url == null || url is String) && (pin ?? legacy) is String) {
        await box.put('cosmeticCatalogV31', {
          if (url != null) 'cdnBaseUrl': url,
          if (pin != null) 'originalsSha256': pin else 'catalogSha256': legacy,
        });
      } else {
        await box.delete('cosmeticCatalogV31');
      }
    } on HiveError catch (error) {
      debugPrint('Cosmetics configuration cache: ${error.runtimeType}');
    }
  }

  NovaDocument _document(String path) => NovaStore.instance.doc(path);

  Stream<Map<String, dynamic>?> _watch(String path) =>
      _document(path).snapshots().map((s) => s.data());

  Stream<Map<String, dynamic>?> config() =>
      _watch('app_config/avatar_decorations');

  Stream<Set<String>> favorites(String uid) =>
      _document('avatar_favorites/$uid').snapshots().map(
        (s) => _favorites(s.data()?['ids'] as List?),
      );

  Future<void> favorite(String uid, String id, bool add) =>
      _document('avatar_favorites/$uid').set({
        'ids': add ? NovaField.arrayUnion([id]) : NovaField.arrayRemove([id]),
      }, merge: true);

  Stream<void> accessChanges(String path) => _watch(path).skip(1).map((_) {});

  Stream<DecorationSnapshot?> selection(String uid) =>
      _watch('avatar_decorations/$uid').map((row) {
        if (row == null) return null;
        final effect = row['effectId'] as String?;
        final plate = row['nameplateId'] as String?;
        return (
          avatar: (
            id: row['id'] as String? ?? 'none',
            until: (row['validUntil'] as Timestamp?)?.toDate(),
          ),
          nameplate: plate == null
              ? null
              : (
                  id: plate,
                  until: (row['nameplateValidUntil'] as Timestamp?)?.toDate(),
                ),
          effect: effect == null
              ? null
              : (
                  id: effect,
                  until: (row['effectValidUntil'] as Timestamp?)?.toDate(),
                ),
        );
      });

  Future<Map> _call(
    String uid,
    String name, [
    Map<String, String>? body,
  ]) async {
    if (session != (uid: uid, member: true))
      throw Exception('sign_in_required');
    final result = await novaMemberCall(name, const Duration(seconds: 20), {
      ...?body,
      'owner': uid,
    });
    if (session != (uid: uid, member: true)) throw Exception('account_changed');
    return result;
  }

  Future<DecorationAccess> access(String uid) async {
    final row = await _call(uid, 'avatarDecorationAccess');
    final refreshAt = row['refreshAt'] as int?;
    final entries = row['access'] as Map;
    return (
      access: {
        for (final entry in entries.entries)
          entry.key as String: (
            kind: entry.value['kind'] as String,
            allowed: entry.value['allowed'] == true,
          ),
      },
      refreshIn: refreshAt == null
          ? null
          : Duration(milliseconds: refreshAt - (row['serverTimeMs'] as int)),
    );
  }

  Future<void> reset(String uid) async {
    final row = await _call(uid, 'avatarDecorationApply', {
      'id': 'none',
      'slot': 'all',
    });
    if (row['id'] != 'none')
      throw const FormatException('Unexpected selection');
  }

  Future<void> apply(String uid, String id, DecorationSlot slot) async {
    final row = await _call(uid, 'avatarDecorationApply', {
      'id': id,
      if (slot != DecorationSlot.avatar) 'slot': slot.name,
    });
    if (row['id'] != id) throw const FormatException('Unexpected selection');
  }
}

/// A document listener is shared by all mounted avatars of the same user.
/// A missing document permits the legacy renderer; explicit 'none' overrides it.
class DecorationSelections {
  DecorationSelections(this.service);
  final DecorationService service;
  final _entries = <String, _Entry>{};
  String? _viewer;

  void bind(String? viewer) {
    if (_viewer == viewer) return;
    _viewer = viewer;
    for (final entry in _entries.values) {
      entry.stop();
      entry.avatar.update(null);
      entry.effect.update(null);
      entry.nameplate.update(null);
      if (viewer != null) entry.start(service);
    }
  }

  ValueListenable<String?> retain(
    String uid, {
    DecorationSlot slot = DecorationSlot.avatar,
  }) {
    final entry = _entries.putIfAbsent(uid, () => _Entry(uid));
    if (++entry.references == 1 && _viewer != null) entry.start(service);
    return switch (slot) {
      DecorationSlot.avatar => entry.avatar,
      DecorationSlot.effect => entry.effect,
      DecorationSlot.nameplate => entry.nameplate,
    };
  }

  void release(String uid) {
    final entry = _entries[uid]!;
    if (--entry.references > 0) return;
    _entries.remove(uid);
    entry.stop();
    entry.avatar.dispose();
    entry.effect.dispose();
    entry.nameplate.dispose();
  }
}

class _Entry {
  _Entry(this.uid);
  final String uid;
  int references = 0;
  final avatar = _Selection();
  final effect = _Selection();
  final nameplate = _Selection();
  StreamSubscription? _subscription;

  void start(DecorationService service) {
    _subscription = service
        .selection(uid)
        .listen(
          (row) {
            avatar.update(row?.avatar);
            effect.update(row?.effect);
            nameplate.update(row?.nameplate);
          },
          onError: (Object error) {
            avatar.update((id: 'none', until: null));
            effect.update(null);
            nameplate.update(null);
            debugPrint('Decoration sync: ${error.runtimeType}');
          },
        );
  }

  void stop() => _subscription?.cancel();
}

class _Selection extends ValueNotifier<String?> {
  _Selection() : super(null);
  Timer? _expiry;

  void update(DecorationSelection? selection) {
    _expiry?.cancel();
    final id = selection == null ? null : activeDecorationId(selection.id);
    final remaining = id == 'none'
        ? null
        : selection?.until?.difference(DateTime.now());
    if (remaining != null) {
      if (remaining <= Duration.zero) {
        value = 'none';
        return;
      }
      _expiry = Timer(remaining, () => value = 'none');
    }
    value = id;
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }
}
