import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

/// A forced refresh is shared across the store, media, world and member API.
/// Never keep the resolved token or join a guest request after a UID upgrade.
abstract final class SessionTokens {
  static final _refreshes = <(String, bool), Future<String?>>{};

  static Future<String?> read(User user, {bool refresh = false}) {
    final key = (user.uid, user.isAnonymous);
    final pending = _refreshes[key];
    if (pending != null) return pending;
    if (!refresh) return user.getIdToken();
    return _refreshes[key] = user
        .getIdToken(true)
        .timeout(const Duration(seconds: 15))
        .whenComplete(() {
          _refreshes.remove(key);
        });
  }

  static Future<IdTokenResult> claims(User user, {bool refresh = false}) async {
    if (refresh || _refreshes.containsKey((user.uid, user.isAnonymous))) {
      await read(user, refresh: refresh);
    }
    return user.getIdTokenResult().timeout(const Duration(seconds: 15));
  }
}
