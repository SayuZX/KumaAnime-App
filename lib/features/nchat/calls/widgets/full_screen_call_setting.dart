import 'dart:async';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:material_ui/material_ui.dart';

class FullScreenCallSetting extends StatefulWidget {
  const FullScreenCallSetting({super.key});

  @override
  State<FullScreenCallSetting> createState() => _FullScreenCallSettingState();
}

class _FullScreenCallSettingState extends State<FullScreenCallSetting> {
  AppLifecycleListener? _listener;
  bool _needed = false;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onResume: _refresh);
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final needed = await CallNative.needsFullScreenPermission;
    if (mounted && needed != _needed) setState(() => _needed = needed);
  }

  @override
  void dispose() {
    _listener?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_needed) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    return NChatSettingsRow(
      label: loc.localeName == 'id'
          ? 'Izinkan panggilan masuk layar penuh'
          : 'Allow full-screen incoming calls',
      icon: AppIcons.call,
      onTap: () async {
        if (!await CallNative.openFullScreenPermission() && mounted) {
          AppNotification.warning(loc.setupPermissionDenied);
        }
      },
    );
  }
}
