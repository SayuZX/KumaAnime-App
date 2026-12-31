import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:path_provider/path_provider.dart';

abstract final class StartupReport {
  static bool _saved = false;

  static void record(String stage, Object error, StackTrace stack) {
    // Exception messages may contain signed URLs, credentials or account data.
    final summary = '[NOVA] $stage: ${error.runtimeType}';
    final frames = stack.toString().split('\n').take(24).join('\n');
    Logs.app.log(summary, addToBuffer: true);
    if (!kDebugMode) debugPrint('$summary\n$frames');
    if (_saved) return;
    _saved = true;
    unawaited(_save('${DateTime.now().toUtc()} $summary\n$frames'));
  }

  static Future<void> _save(String report) async {
    try {
      final directory = await getApplicationSupportDirectory();
      await File('${directory.path}/last-crash.log').writeAsString(report, flush: true);
    } catch (error) {
      _saved = false;
      debugPrint('[NOVA] Crash report storage: ${error.runtimeType}');
    }
  }
}

/// A timeout bounds the caller, not the native operation. Never race a second
/// initialization against an operation that may still own platform resources.
Future<bool> startService(
  String name,
  FutureOr<void> Function() start, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  try {
    await Future<void>.sync(start).timeout(timeout);
    return true;
  } catch (error, stack) {
    StartupReport.record(name, error, stack);
    return false;
  }
}
