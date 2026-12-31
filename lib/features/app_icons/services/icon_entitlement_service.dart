import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';

import 'launcher_icon_service.dart';

class IconAccess {
  const IconAccess({
    this.active = false,
    this.expiresAt,
    this.restored = false,
    this.unavailable = false,
  });

  final bool active;
  final DateTime? expiresAt;
  final bool restored;
  final bool unavailable;
}

/// Only native code owns the verified lease. Dart never supplies an access
/// flag or deadline, including when the network is unavailable.
class IconEntitlementService {
  const IconEntitlementService();

  static String? _member(User? user) =>
      user == null || user.isAnonymous ? null : user.uid;
  String? get uid => _member(FirebaseAuth.instance.currentUser);
  Stream<String?> get accounts =>
      FirebaseAuth.instance.userChanges().map(_member).distinct();
  Stream<String> get changes => SubscriptionService.membershipChanges;

  Future<IconAccess> refresh() async {
    final value = await LauncherIconService.channel
        .invokeMapMethod<String, dynamic>('getAccess');
    if (value == null || value['active'] is! bool) {
      throw PlatformException(code: 'entitlement_unavailable');
    }
    final expiry = value['expiresAt'] as int?;
    final until = expiry == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(expiry);
    return IconAccess(
      active:
          value['active'] == true &&
          value['unavailable'] != true &&
          (until == null || until.isAfter(DateTime.now())),
      expiresAt: until,
      restored: value['restored'] == true,
      unavailable: value['unavailable'] == true,
    );
  }
}
