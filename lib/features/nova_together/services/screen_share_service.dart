import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';

import 'rtc_service.dart';

/// Owns one system grant. A reconnect always needs a new explicit consent.
final class ScreenShareService {
  static const platform = MethodChannel('nova/together/media');
  static bool get supported => Platform.isAndroid || Platform.isIOS;
  bool _disposed = false;
  bool _listening = false;
  String? _id;
  MediaStream? _screen;
  bool _revoked = false;
  VoidCallback? onStopped;
  bool get revoked => _revoked;

  Future<bool> request() async {
    if (_disposed || !supported || !CallNative.canShowMedia) return false;
    if (Platform.isIOS)
      return await platform.invokeMethod<bool>('available') == true;
    final granted = await platform.invokeMethod<bool>('request');
    return !_disposed && granted == true && CallNative.canShowMedia;
  }

  void _guard() {
    if (!CallNative.canShowMedia) _revoke();
  }

  void _revoke() {
    if (_revoked || _disposed || !_listening) return;
    _revoked = true;
    for (final track
        in _screen?.getVideoTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = false;
    }
    onStopped?.call();
  }

  Future<MediaStream> start(int quality, bool internalAudio) async {
    if (_disposed || !CallNative.canShowMedia)
      throw StateError('projection_blocked');
    final stream = await createLocalMediaStream('local');
    try {
      if (_disposed || !CallNative.canShowMedia)
        throw StateError('projection_blocked');
      _id = stream.id;
      _revoked = false;
      _listening = true;
      DeviceProtection.instance.addListener(_guard);
      platform.setMethodCallHandler((event) async {
        if (event.method == 'ended' && event.arguments == _id) _revoke();
      });
      final profile = RtcService.profiles[quality];
      final started = await platform.invokeMethod<bool>('start', {
        'id': stream.id,
        'height': profile.height,
        'fps': profile.fps,
        'audio': internalAudio,
      });
      if (started != true ||
          _revoked ||
          _disposed ||
          !CallNative.canShowMedia) {
        throw StateError('projection_denied');
      }
      // flutter_webrtc 1.7's only public refresh for native-injected tracks.
      // getTracks() alone returns the original empty Dart-side list.
      await stream.getMediaTracks();
      if (_revoked || _disposed || !CallNative.canShowMedia) {
        throw StateError('projection_revoked');
      }
      stream.getVideoTracks().single.onEnded = _revoke;
      return _screen = stream;
    } catch (_) {
      try {
        for (final track in stream.getVideoTracks()) {
          await track.stop();
        }
      } finally {
        try {
          await stop();
        } finally {
          await stream.dispose();
        }
      }
      rethrow;
    }
  }

  Future<void> pause(bool paused) async {
    final track = _screen!.getVideoTracks().single;
    if (!paused && (_revoked || !CallNative.canShowMedia)) {
      throw StateError('projection_blocked');
    }
    if (await platform.invokeMethod<bool>('pause', {
          'id': _id,
          'paused': paused,
        }) !=
        true) {
      throw StateError('projection_pause');
    }
    if (!_disposed && !_revoked && _screen != null) track.enabled = !paused;
  }

  Future<void> stop() async {
    final id = _id;
    _id = null;
    _screen = null;
    if (!_listening) return;
    _listening = false;
    DeviceProtection.instance.removeListener(_guard);
    platform.setMethodCallHandler(null);
    await platform.invokeMethod<void>('stop', id);
  }

  Future<void> dispose() {
    _disposed = true;
    onStopped = null;
    return stop();
  }
}
