import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/security/checks/antiDebugCheck.dart';
import 'package:kumaanime/core/security/checks/copyrightCheck.dart';
import 'package:kumaanime/core/security/checks/integrityCheck.dart';
import 'package:kumaanime/core/security/checks/tokenCheck.dart';
import 'package:kumaanime/core/security/securityBindings.dart';

class SecurityInit {
  static final ValueNotifier<bool> verified = ValueNotifier<bool>(false);
  static int failCount = 0;

  static bool get isVerified => verified.value;

  static Timer? _timer;

  static Future<bool> initialize() async {
    verified.value = false;
    failCount = 0;

    if (!Platform.isAndroid) {
      verified.value = true;
      return true;
    }

    if (kDebugMode) {
      verified.value = true;
      return true;
    }

    try {
      final ok = _runChecks();
      verified.value = ok;

      _timer?.cancel();
      _timer = Timer.periodic(const Duration(minutes: 2), (_) {
        final cur = _runChecks();
        if (!cur) failCount++;
        if (verified.value != cur) verified.value = cur;
      });
      return ok;
    } catch (error, stack) {
      _report(error, stack);
      verified.value = false;
      return false;
    }
  }

  static bool _runChecks() {
    try {
      if (!SecurityBindings.load()) return false;
      if (SecurityBindings.integrityOk() == 0) return false;
      if (!IntegrityCheck.verify()) return false;
      if (!CopyrightCheck.verify()) return false;
      if (!TokenCheck.verify()) return false;
      if (!AntiDebugCheck.verify()) return false;
      return true;
    } catch (error, stack) {
      _report(error, stack);
      return false;
    }
  }

  static void _report(Object error, StackTrace stack) {
    Logs.app.log('[SECURITY] Native verification: ${error.runtimeType}', addToBuffer: true);
    FlutterError.reportError(FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'Nova native verification',
    ));
  }

  static void dispose() {
    _timer?.cancel();
  }
}
