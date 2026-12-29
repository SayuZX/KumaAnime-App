import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';

/// Concurrent menu and sheet actions share one loading notification.
abstract final class GlobalBusy {
  static int _count = 0;
  static VoidCallback? _dismiss;
  static Timer? _delay;

  static Future<T> run<T>(String message, Future<T> Function() action) async {
    if (++_count == 1) {
      _delay = Timer(const Duration(milliseconds: 250), () {
        _dismiss = AppNotification.loading(message);
      });
    }
    try {
      return await action();
    } finally {
      if (--_count == 0) {
        _delay?.cancel();
        _delay = null;
        _dismiss?.call();
        _dismiss = null;
      }
    }
  }
}
