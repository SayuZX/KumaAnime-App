import 'dart:async';
import 'dart:collection';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/feedback/app_loading.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

part 'notification_controller.dart';
part 'notification_capsule.dart';
part 'notification_motion.dart';
part 'notification_style.dart';

enum _Kind { success, error, warning, info, loading, progress }

abstract final class AppNotification {
  static _HostState? _host;

  static void success(
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) => _host?.show(_Kind.success, message, duration, actionLabel, onAction);

  static void error(
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) => _host?.show(_Kind.error, message, duration, actionLabel, onAction);

  static void warning(
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) => _host?.show(_Kind.warning, message, duration, actionLabel, onAction);

  static void info(
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) => _host?.show(_Kind.info, message, duration, actionLabel, onAction);

  /// The returned callback closes only this operation, even while queued.
  static VoidCallback loading(String message) {
    final host = _host;
    final notice = host?.enqueue(_Notice(_Kind.loading, message.trim()));
    return () {
      if (notice != null && host!.mounted) host.dismiss(notice);
    };
  }

  /// Reuse the same message to update a fraction in [0, 1] in place.
  /// Reaching 1 automatically dismisses the completed operation.
  static void progress(String message, double value) {
    if (!value.isFinite) return;
    _host?.enqueue(
      _Notice(_Kind.progress, message.trim(), progress: value.clamp(0.0, 1.0)),
    );
  }

  static void dismiss() => _host?.dismiss();
}
