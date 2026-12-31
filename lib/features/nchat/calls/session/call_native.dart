import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/calls/session/call_avatar.dart';
import 'package:kumaanime/features/nchat/calls/session/call_notification.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

abstract final class CallNative {
  static const _calls = MethodChannel('nova/nchat/calls');
  static const _utils = MethodChannel('kumaanime.app/utils');
  static final inPip = ValueNotifier(false);
  static final _mini = ValueNotifier<({CallSessionLease lease, bool muted})?>(
    null,
  );
  static ValueListenable<({CallSessionLease lease, bool muted})?> get miniMic =>
      _mini;

  static void setMiniMuted(CallSessionLease lease, bool muted) {
    final service = _active;
    if (service == null || service.lease != lease || !lease.minimized) return;
    service._setMuted(muted);
  }

  static AppLocalizations? _loc;
  static NChatNativeCallService? _active;
  static bool get _android => defaultTargetPlatform == TargetPlatform.android;
  static bool get _apple => defaultTargetPlatform == TargetPlatform.iOS;

  static void bind(AppLocalizations loc, VoidCallback restore) {
    _loc = loc;
    if (!_android && !_apple) return;
    _calls.setMethodCallHandler((event) async {
      if (event.method == 'pip') {
        inPip.value = _active?._open == true && canShowMedia &&
            event.arguments == true;
        return true;
      }
      final service = _active;
      final lease = CallSessionManager.instance.forNativeAction(
        event.arguments,
      );
      if (service == null || lease != service.lease) return false;
      return service._dispatch(event.method, restore);
    });
    _active?.refresh();
  }

  static void unbind() {
    _loc = null;
    if (_android || _apple) _calls.setMethodCallHandler(null);
  }

  static Future<void> utils(String method, [Map<String, dynamic>? args]) async {
    if (!_android) return;
    if (method == 'setCallMode' && args?['active'] == true && !canShowMedia) {
      return;
    }
    try {
      await _utils.invokeMethod<void>(method, args);
    } on PlatformException catch (error) {
      Logs.messages.log('Call $method: ${error.code}');
    } on MissingPluginException {
      Logs.messages.log('Call $method: platform detached');
    }
  }

  static Future<bool> _invoke(String name, [Object? args]) async {
    try {
      return await _calls.invokeMethod<bool>(name, args) ?? false;
    } on PlatformException catch (error) {
      Logs.messages.log('Call $name: ${error.code}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> autoPip(bool enabled, {int? texture}) async {
    final allow = enabled && canShowMedia;
    if (_android) await _invoke('autoPip', allow);
    if (_apple) await _invoke('autoPip', allow ? texture : null);
  }

  static Future<bool> get needsFullScreenPermission async =>
      _android && await _invoke('needsFullScreenPermission');

  static Future<bool> openFullScreenPermission() async =>
      _android && await _invoke('openFullScreenPermission');

  static bool get canShowMedia {
    final guard = DeviceProtection.instance;
    return !guard.protected && !guard.policy.recents && !guard.sensitiveActive;
  }

  static Future<bool> enterPip() async =>
      (_android || _apple) && canShowMedia && await _invoke('enterPip');
  static Future<bool> get supportsPip async =>
      (_android || _apple) && canShowMedia && await _invoke('supportsPip');
  static Future<bool> get needsBluetoothPermission async =>
      _android && await _invoke('bluetoothPermission');
}

/// A lease owns both the platform session and its controls. Native surfaces
/// request explicit target states; they never toggle a stale WebRTC session.
final class NChatNativeCallService {
  NChatNativeCallService({
    required this.lease,
    required this.controls,
    required this.toggleMic,
    required this.selectOutput,
    required this.showPeer,
    this.videoActive,
    this.answer,
    this.avatar,
  });

  final CallSessionLease lease;
  final CallMediaControls Function() controls;
  final VoidCallback toggleMic;
  final Future<bool> Function(String) selectOutput;
  final bool Function() showPeer;
  final bool Function()? videoActive;
  final Future<bool> Function()? answer;
  final String? avatar;
  bool _registered = false;
  bool _projection = false;
  bool _stopped = false;
  NChatCallNotification? _last;
  CallAvatarRequest? _image;

  bool get _open =>
      !_stopped && lease.current && lease.phase != CallPhase.ending;

  Future<bool> _dispatch(String action, VoidCallback restore) async {
    if (!_open) return false;
    switch (action) {
      case 'restore':
        if (DeviceProtection.instance.sensitiveActive) return false;
        restore();
        return true;
      case 'notificationsDisabled':
        final loc = CallNative._loc;
        if (loc == null) return false;
        AppNotification.info(
          loc.setupPermissionDenied,
          actionLabel: loc.stateOpenSettings,
          onAction: openAppSettings,
        );
        return true;
      case 'hangUp':
        await lease.leave();
        return true;
      case 'answer':
        if (answer == null ||
            lease.phase != CallPhase.ringing ||
            !CallNative.canShowMedia)
          return false;
        return answer!();
      case 'mute':
      case 'unmute':
        return _setMuted(action == 'mute');
      case 'speaker':
      case 'earpiece':
      case 'bluetooth':
      case 'wired-headset':
        if (!CallNative.canShowMedia || controls().nextOutput != action) {
          return false;
        }
        return selectOutput(action);
      default:
        return false;
    }
  }

  bool _setMuted(bool mute) {
    if (!_open) return false;
    final current = controls();
    if (current.muted == mute) return true;
    if (!current.canMute || (!mute && !CallNative.canShowMedia)) return false;
    toggleMic();
    return controls().muted == mute;
  }

  NChatCallNotification _snapshot(AppLocalizations loc) {
    final visible = CallNative.canShowMedia;
    final peer = visible && showPeer();
    final media = controls();
    final settings = NChatSettings.instance;
    return (
      id: lease.nativeId,
      title: peer && lease.title.trim().isNotEmpty
          ? lease.title
          : lease.group
          ? loc.ntNativeRoom
          : loc.ncCall,
      group: lease.group,
      showAvatar:
          peer &&
          !lease.group &&
          !settings.flag('dataSaver') &&
          !settings.flag('disableBackgroundDownloads'),
      video: _projection || (videoActive?.call() ?? lease.video),
      incoming: answer != null,
      projection: _projection,
      phase: lease.phase,
      status: lease.statusLabel(loc),
      connectedAt: lease.connectedAt?.millisecondsSinceEpoch,
      controls: (
        muted: media.muted,
        canMute: media.canMute && (visible || !media.muted),
        nextOutput: visible ? media.nextOutput : null,
      ),
      loc: loc,
    );
  }

  Future<bool> reportIncoming() async {
    if (!CallNative._apple || !CallNative.canShowMedia) return false;
    return _start('incoming', camera: false);
  }

  Future<bool> foreground({
    required bool camera,
    bool projection = false,
  }) async {
    if (!_open) return false;
    if (!CallNative._android && !CallNative._apple) return !projection;
    if (projection && !CallNative.canShowMedia) return false;
    final previous = _projection;
    _projection = projection;
    final started = await _start('foreground', camera: camera);
    if (!started) {
      _projection = previous;
      refresh();
      return false;
    }
    // The OS consent sheet and service promotion are asynchronous. A secure
    // view may have opened before capture was actually authorized.
    if (projection && !CallNative.canShowMedia) {
      _projection = false;
      await _start('foreground', camera: camera);
      return false;
    }
    return true;
  }

  Future<bool> _start(String method, {required bool camera}) async {
    final loc = CallNative._loc;
    if (!_open || loc == null) return false;
    CallNative._active = this;
    final snapshot = _snapshot(loc);
    final started = await CallNative._invoke(method, {
      ...snapshot.payload(),
      'camera': camera,
    });
    if (!started || !_open) return false;
    if (!_registered) {
      DeviceProtection.instance.addListener(_protectionChanged);
      NChatSettings.instance.addListener(refresh);
      CallSessionManager.instance.addListener(refresh);
      _registered = true;
    }
    _last = snapshot;
    refresh();
    return true;
  }

  void _protectionChanged() {
    if (!_open) return;
    if (!CallNative.canShowMedia) {
      CallNative.inPip.value = false;
      unawaited(CallNative.autoPip(false));
      if (!lease.group)
        unawaited(CallNative.utils('setCallMode', {'active': false}));
    }
    refresh();
  }

  void refresh() {
    final loc = CallNative._loc;
    if (!_registered || !_open || loc == null) return;
    final next = _snapshot(loc);
    if (lease.group) {
      CallNative._mini.value = lease.minimized && next.controls.canMute
          ? (lease: lease, muted: next.controls.muted)
          : null;
    }
    if (_last != next) {
      _last = next;
      unawaited(CallNative._invoke('update', next.payload()));
    }
    if (!CallNative._android) return;
    if (!next.showAvatar) {
      _image?.cancel();
      _image = null;
    } else if (_image == null) {
      _image = CallAvatarRequest(avatar ?? '', (png) {
        if (_open && _last?.showAvatar == true) {
          unawaited(
            CallNative._invoke('avatar', {'id': lease.nativeId, 'png': png}),
          );
        }
      });
    }
  }

  Future<void> silence() async {
    if (!_open || !_registered || !CallNative._apple) return;
    await CallNative._invoke('silence', {'id': lease.nativeId});
  }

  Future<void> stop([CallEndReason? reason]) async {
    if (_stopped) return;
    _stopped = true;
    _image?.cancel();
    if (_registered) {
      DeviceProtection.instance.removeListener(_protectionChanged);
      NChatSettings.instance.removeListener(refresh);
      CallSessionManager.instance.removeListener(refresh);
    }
    if (CallNative._active != this) return;
    CallNative._active = null;
    CallNative._mini.value = null;
    await CallNative._invoke('stop', {
      'id': lease.nativeId,
      'reason': reason?.name,
    });
    CallNative.inPip.value = false;
  }
}
