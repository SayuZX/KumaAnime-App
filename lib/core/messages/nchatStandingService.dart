import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/socialService.dart';

class NChatStandingService {
  NChatStandingService._();

  static final NChatStandingService instance = NChatStandingService._();

  static const String _standingField = 'standing';
  static const String _connectionsField = 'connections';
  static const String _questsCollection = 'nchat_quests';

  NovaStore get _db => NovaStore.instance;

  String? get uid => SocialService.instance.uid;

  bool get available =>
      FirebaseBootstrap.supportsMobile &&
      SocialService.instance.isOnline &&
      uid != null;

  NovaDocument get _account {
    final owner = uid;
    if (!available || owner == null || owner != _db.currentUid) {
      throw StateError('Account standing unavailable');
    }
    return _db.collection('users').doc(owner);
  }

  NChatStanding _readStanding(NovaSnapshot snapshot) {
    final data = snapshot.data();
    if (snapshot.id != uid ||
        snapshot.id != _db.currentUid ||
        data == null ||
        data.isEmpty) {
      throw StateError('Account standing unavailable');
    }
    // The server lifts a restriction by deleting the field, not the profile.
    final value = data.containsKey(_standingField)
        ? nchatStandingFrom(data[_standingField]?.toString())
        : NChatStanding.allGood;
    if (snapshot.fromCache && value == NChatStanding.allGood) {
      throw StateError('Account standing not verified');
    }
    return value;
  }

  Future<NChatStanding> fetch() async => _readStanding(await _account.get());

  Stream<NChatStanding> watch() async* {
    var received = false;
    yield* _account
        .snapshots()
        .skipWhile((snapshot) => snapshot.fromCache)
        .map((snapshot) {
          received = true;
          // Once live, a cached emission signals a dropped connection.
          if (snapshot.fromCache) throw StateError('Account standing offline');
          return _readStanding(snapshot);
        })
        .timeout(
          const Duration(seconds: 12),
          onTimeout: (sink) {
            // A live, unchanged profile doesn't send periodic updates.
            if (received) return;
            sink.addError(TimeoutException('Account standing unavailable'));
            sink.close();
          },
        );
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
