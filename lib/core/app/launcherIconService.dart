import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';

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

  Future<bool> canCustomize() async {
    _requireAndroid();
    if (!await FirebaseBootstrap.ensureInitialized()) {
      throw PlatformException(code: 'entitlement_unavailable');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return false;
    final verified = await _channel.invokeMethod<bool>('getAccess');
    if (verified == null || FirebaseAuth.instance.currentUser?.uid != user.uid) {
      throw PlatformException(code: 'entitlement_unavailable');
    }
    return verified;
  }

  Future<String> apply(String id) async {
    _requireAndroid();
    if (!icons.any((icon) => icon.id == id)) {
      throw ArgumentError.value(id, 'id', 'Unknown launcher icon');
    }
    // The native handler verifies a non-default choice again at apply time.
    if (id != 'default' && !await FirebaseBootstrap.ensureInitialized()) {
      throw PlatformException(code: 'entitlement_unavailable');
    }
    final applied =
        await _channel.invokeMethod<String>('applyIcon', {'id': id});
    if (applied != id || await selection() != id) {
      throw PlatformException(code: 'icon_change_failed');
    }
    return id;
  }

  void _requireAndroid() {
    if (!supported) throw PlatformException(code: 'unsupported');
  }
}
