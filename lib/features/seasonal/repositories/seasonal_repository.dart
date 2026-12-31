import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/database/nova_store.dart';

class SeasonalRepository {
  const SeasonalRepository();

  Stream<(String, bool)?> sessions() {
    if (!FirebaseBootstrap.initialized) return const Stream.empty();
    return FirebaseAuth.instance
        .userChanges()
        .map((user) => user == null ? null : (user.uid, user.isAnonymous))
        .distinct();
  }

  // NovaStore scopes its offline view and live subscription by UID and origin.
  Stream<Map<String, dynamic>?> updates() => NovaStore.instance
      .doc('app_config/nova_seasonal')
      .snapshots()
      .map((snapshot) => snapshot.data());
}
