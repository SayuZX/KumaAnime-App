import 'package:flutter/services.dart';

import '../models/app_icon_model.dart';
import 'icon_entitlement_service.dart';
import 'launcher_icon_service.dart';

class AppIconService {
  AppIconService({
    this.launcher = const LauncherIconService(),
    this.entitlements = const IconEntitlementService(),
  });

  final LauncherIconService launcher;
  final IconEntitlementService entitlements;
  List<AppIconModel> _icons = const [];
  List<AppIconModel> get icons => _icons;

  Future<({String selected, IconAccess access})> refresh() async {
    if (_icons.isEmpty) _icons = await AppIconModel.load();
    final access = await entitlements.refresh();
    final selected = await launcher.selection();
    if (!_icons.any((icon) => icon.id == selected)) {
      throw PlatformException(code: 'invalid_selection');
    }
    return (selected: selected, access: access);
  }

  Future<void> apply(String id, String? uid, IconAccess access) async {
    final icon = _icons.where((icon) => icon.id == id).firstOrNull;
    if (icon == null) throw PlatformException(code: 'invalid_icon');
    if (icon.requiresPremium &&
        (uid == null ||
            uid != entitlements.uid ||
            !access.active ||
            access.expiresAt?.isAfter(DateTime.now()) == false)) {
      throw PlatformException(code: 'subscription_required');
    }
    await launcher.apply(id, uid);
  }
}
