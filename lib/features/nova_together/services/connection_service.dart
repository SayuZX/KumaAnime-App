import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/monetization/novaFunctions.dart';

final class ConnectionService {
  int _attempts = 0;

  void connected() => _attempts = 0;

  Duration? retry(Object error) {
    final transient =
        error is TimeoutException ||
        error is SocketException ||
        error is NovaMemberException &&
            const {
              'aborted',
              'deadline-exceeded',
              'unavailable',
            }.contains(error.code);
    if (!transient || _attempts >= 3) return null;
    return Duration(seconds: 1 << _attempts++);
  }
}
