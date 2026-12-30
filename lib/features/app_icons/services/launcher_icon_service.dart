import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/app_icon_model.dart';

class LauncherIconService {
  const LauncherIconService();

  static const channel = MethodChannel('kumaanime.app/launcher_icon');
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<String> selection() async {
    final selected = await channel.invokeMethod<String>('getSelection');
    if (selected == null) throw PlatformException(code: 'invalid_selection');
    return selected;
  }

  Future<void> reconcileLocal(String? uid) async {
    await channel.invokeMethod<String>('reconcileLocal', {'uid': uid});
  }

  Future<void> apply(String id, String? uid) async {
    if (id != AppIconModel.defaultId && uid == null) {
      throw PlatformException(code: 'subscription_required');
    }
    final applied = await channel.invokeMethod<String>('applyIcon', {
      'id': id,
      'uid': uid,
    });
    if (applied != id || await selection() != id) {
      throw PlatformException(code: 'icon_change_failed');
    }
  }
}
