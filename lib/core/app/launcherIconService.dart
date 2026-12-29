import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';

class LauncherIconOption {
  final String id;
  final String name;

  const LauncherIconOption(this.id, this.name);

  bool get isDefault => id == 'default';
  String get asset => 'assets/launcher_icons/webp/$id.webp';
}

/// Independent of profile cosmetics. Android persists the enabled launcher alias.
class LauncherIconService {
  LauncherIconService._();

  static final instance = LauncherIconService._();
  static const _channel = MethodChannel('kumaanime.app/launcher_icon');
  static const icons = <LauncherIconOption>[
    LauncherIconOption('default', 'Nova'),
    LauncherIconOption('sakura', 'Sakura'),
    LauncherIconOption('amber', 'Amber'),
    LauncherIconOption('mint', 'Mint'),
    LauncherIconOption('midnight', 'Midnight'),
    LauncherIconOption('frost', 'Frost'),
  ];

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<String> selection() async {
    _requireAndroid();
    final id = await _channel.invokeMethod<String>('getSelection');
    if (!icons.any((icon) => icon.id == id)) {
      throw PlatformException(code: 'invalid_selection');
    }
    return id!;
  }

  Future<bool> _synchronizeSubscription() async {
    if (!await FirebaseBootstrap.ensureInitialized()) {
      throw PlatformException(code: 'entitlement_unavailable');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return false;
    try {
      final access = await callNovaFunction('subscriptionSyncAccess');
      if (FirebaseAuth.instance.currentUser?.uid != user.uid ||
          access['uid'] != user.uid ||
          access['active'] is! bool) {
        throw PlatformException(code: 'entitlement_unavailable');
      }
      return access['active'] == true;
    } on MonetizationException catch (error) {
      // Unreachable authority is unknown, not evidence that a subscriber is unpaid.
      throw PlatformException(
        code: 'entitlement_unavailable',
        message: error.reason,
      );
    }
  }

  Future<bool> canCustomize() async {
    _requireAndroid();
    if (!await _synchronizeSubscription()) return false;
    final verified = await _channel.invokeMethod<bool>('getAccess');
    if (verified != true) {
      throw PlatformException(code: 'entitlement_unavailable');
    }
    return true;
  }

  Future<String> apply(String id) async {
    _requireAndroid();
    if (!icons.any((icon) => icon.id == id)) {
      throw ArgumentError.value(id, 'id', 'Unknown launcher icon');
    }
    if (id != 'default' && !await _synchronizeSubscription()) {
      throw PlatformException(code: 'subscription_required');
    }
    // The backend has reconciled the paid period. Native code independently
    // checks those protected Firebase fields before applying a non-default icon.
    final applied =
        await _channel.invokeMethod<String>('applyIcon', {'id': id});
    if (applied != id) throw PlatformException(code: 'icon_change_failed');
    return applied!;
  }

  void _requireAndroid() {
    if (!supported) throw PlatformException(code: 'unsupported');
  }
}
