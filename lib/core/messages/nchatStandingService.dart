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

  Future<NChatStanding> fetch() async {
    if (!available) return NChatStanding.allGood;
    try {
      final snap = await _db.collection('users').doc(uid).get();
      final data = snap.data();
      if (data == null) return NChatStanding.allGood;
      return nchatStandingFrom(data[_standingField]?.toString());
    } catch (err) {
      Logs.messages.log('[NCHAT] standing fetch failed: $err');
      return NChatStanding.allGood;
    }
  }

  Stream<NChatStanding> watch() {
    if (!available) return Stream.value(NChatStanding.allGood);
    try {
      return _db
          .collection('users')
          .doc(uid)
          .snapshots()
          .map((snap) =>
              nchatStandingFrom(snap.data()?[_standingField]?.toString()))
          .transform(
        StreamTransformer<NChatStanding, NChatStanding>.fromHandlers(
          handleError:
              (Object err, StackTrace stack, EventSink<NChatStanding> sink) {
            Logs.messages.log('[NCHAT] standing watch failed: $err');
            sink.add(NChatStanding.allGood);
          },
        ),
      );
    } catch (err) {
      Logs.messages.log('[NCHAT] standing watch failed: $err');
      return Stream.value(NChatStanding.allGood);
    }
  }

  Future<List<NChatQuest>> fetchQuests() async {
    if (!available) return const [];
    try {
      final snap = await _db.collection(_questsCollection).limit(100).get();
      final quests = snap.docs
          .map((doc) => NChatQuest.fromMap(doc.data(), doc.id))
          .toList()
        ..sort((a, b) {
          final aEnds = a.endsAt;
          final bEnds = b.endsAt;
          if (aEnds == null && bEnds == null) return a.title.compareTo(b.title);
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

  static int? _orbsValue(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) {
      if (raw.isNaN || raw.isInfinite) return null;
      return raw.toInt();
    }
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  Future<int> orbs() async {
    if (!available) return SocialService.instance.orbsBalance;
    try {
      final wallet = await _db.collection('orb_wallets').doc(uid).get();
      final walletBalance = _orbsValue(wallet.data()?['balance']);
      if (walletBalance != null) return walletBalance;

      final user = await _db.collection('users').doc(uid).get();
      return _orbsValue(user.data()?['orbs']) ??
          SocialService.instance.orbsBalance;
    } catch (err) {
      Logs.messages.log('[NCHAT] orbs fetch failed: $err');
      return SocialService.instance.orbsBalance;
    }
  }
}
