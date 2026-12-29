import 'dart:math' as math;

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';

class XpService {
  XpService._();

  static final XpService instance = XpService._();

  NovaStore get _db => NovaStore.instance;

  bool get available =>
      FirebaseBootstrap.supportsMobile && FirebaseBootstrap.initialized;

  int calculateLevel(int xp) {
    return math.sqrt(xp / 100).floor();
  }

  int getXpForLevel(int level) {
    return level * level * 100;
  }

  double getLevelProgress(int xp) {
    final level = calculateLevel(xp);
    final currentLevelXp = getXpForLevel(level);
    final nextLevelXp = getXpForLevel(level + 1);
    final progress = (xp - currentLevelXp) / (nextLevelXp - currentLevelXp);
    return progress.clamp(0.0, 1.0);
  }

  Future<(int xp, int level)?> getUserXp(String uid) async {
    if (!available || uid.isEmpty) return null;

    try {
      final doc = await _db.collection('users').doc(uid).get();
      if (!doc.exists) return null;

      final data = doc.data()!;
      return (
        (data['xp'] as num?)?.toInt() ?? 0,
        (data['level'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      Logs.messages.log('[XP] getUserXp failed: $e');
      return null;
    }
  }
}
