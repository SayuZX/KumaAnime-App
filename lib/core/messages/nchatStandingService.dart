import 'package:firebase_auth/firebase_auth.dart';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/socialService.dart';

class NChatStandingService {
  NChatStandingService._();

  static final NChatStandingService instance = NChatStandingService._();

  static const _timeout = Duration(seconds: 12);
  static const String _connectionsField = 'connections';
  static const String _questsCollection = 'nchat_quests';

  NovaStore get _db => NovaStore.instance;

  String? get uid => SocialService.instance.uid;

  bool get available =>
      FirebaseBootstrap.supportsMobile &&
      SocialService.instance.isOnline &&
      uid != null;

  String? get memberUid {
    if (!FirebaseBootstrap.initialized) return null;
    final user = FirebaseAuth.instance.currentUser;
    return user == null || user.isAnonymous ? null : user.uid;
  }

  Future<Map<String, dynamic>> call(Map<String, dynamic> data) async {
    if (memberUid == null || data['owner'] != memberUid) {
      throw const NovaMemberException('unauthenticated', 'account_changed');
    }
    return novaMemberCall('nchatStanding', _timeout, data).timeout(_timeout);
  }

  /// Profile updates invalidate the private record; they never grant access.
  Stream<void> changes(String owner) async* {
    if (owner != memberUid) {
      throw const NovaMemberException('unauthenticated', 'account_changed');
    }
    yield* _db.collection('users').doc(owner).snapshots()
        .skipWhile((snapshot) => snapshot.fromCache)
        .map((snapshot) {
          if (owner != memberUid || snapshot.id != owner) {
            throw const NovaMemberException('unauthenticated', 'account_changed');
          }
          final data = snapshot.data();
          return (snapshot.fromCache, data?['standing'], data?['standingRevision']);
        })
        .distinct()
        .map<void>((_) {});
    if (owner != memberUid) {
      throw const NovaMemberException('unauthenticated', 'account_changed');
    }
  }

  Future<List<NChatQuest>> fetchQuests() async {
    if (!available) return const [];
    try {
      final snap = await _db.collection(_questsCollection).limit(100).get();
      final quests =
          snap.docs
              .map((doc) => NChatQuest.fromMap(doc.data(), doc.id))
              .toList()
            ..sort((a, b) {
              final aEnds = a.endsAt;
              final bEnds = b.endsAt;
              if (aEnds == null && bEnds == null)
                return a.title.compareTo(b.title);
              if (aEnds == null) return 1;
              if (bEnds == null) return -1;
              return aEnds.compareTo(bEnds);
            });
      return quests;
    } catch (err) {
      Logs.messages.log('[NCHAT] quests fetch failed: $err');
      rethrow;
    }
  }

  Future<List<NChatConnection>> connectionsOf(String uid) async {
    if (uid.isEmpty || !available) return const [];
    try {
      final snap = await _db.collection('users').doc(uid).get();
      final raw = snap.data()?[_connectionsField];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map(NChatConnection.fromMap)
          .where((c) => c.platform.isNotEmpty || c.handle.isNotEmpty)
          .toList();
    } catch (err) {
      Logs.messages.log('[NCHAT] connections fetch failed: $err');
      return const [];
    }
  }
}
