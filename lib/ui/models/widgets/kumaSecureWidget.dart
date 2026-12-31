import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/security/securityInit.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/startup/widgets/startup_failure.dart';

class KumaSecureWidget extends StatelessWidget {
  final Widget child;

  const KumaSecureWidget({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (kDebugMode || !Platform.isAndroid) return child;

    return ValueListenableBuilder<bool>(
      valueListenable: SecurityInit.verified,
      builder: (context, verified, _) {
        if (verified) return child;
        final language = currentUserSettings?.locale;
        return StartupFailure(
          colors: appTheme,
          locale: language == null ? null : Locale(language),
          timedOut: false,
          verificationFailed: true,
          retrying: false,
          onRetry: SecurityInit.initialize,
        );
      },
    );
  }
}
