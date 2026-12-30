import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';

import 'screen_share_service.dart';

/// Local preferences stay with the call rather than the short-lived Janus feed.
final class RoomAudioSession {
  final _levels = <String, double>{};
  bool deafened = false;
  double sensitivity = .5;
  bool isolation = false;
  bool canShareAudio = false;
  bool canBlur = false;
  bool blurred = false;
  bool canSetSensitivity = false;
  bool canIsolateVoice = false;
  bool _closed = false;
  static const _native = ScreenShareService.platform;

  double volume(String uid) => _levels[uid] ?? 1;

  void setVolume(String uid, double gain) {
    if (!gain.isFinite) return;
    if (gain >= 1) {
      _levels.remove(uid);
    } else {
      _levels[uid] = gain.clamp(0.0, 1.0);
    }
  }

  Future<void> apply(MediaStreamTrack track, String? uid) async {
    final gain = deafened || uid == null ? 0.0 : volume(uid);
    if (gain == 0) {
      track.enabled = false;
    } else if (!_closed && !track.enabled) {
      track.enabled = true;
    }
    await Helper.setVolume(gain, track);
  }

  Future<void> refresh() async {
    if (_closed || !ScreenShareService.supported) return;
    try {
      final capabilities = await _native.invokeMapMethod<String, dynamic>(
        'capabilities',
      );
      if (_closed || capabilities == null) return;
      canShareAudio = capabilities['playback'] == true;
      canBlur = capabilities['portrait'] == true;
      blurred = capabilities['blurred'] == true;
      canSetSensitivity = capabilities['sensitivity'] == true;
      canIsolateVoice = capabilities['isolation'] == true;
      if (Platform.isIOS) isolation = capabilities['isolated'] == true;
    } on PlatformException catch (error) {
      Logs.messages.log('RTC capabilities: ${error.code}');
    } on MissingPluginException {
      // Optional capture controls are hidden on targets without a native bridge.
    }
  }

  Future<bool> _configure(String method, [Object? value]) async {
    if (_closed) return false;
    try {
      return await _native.invokeMethod<bool>(method, value) == true;
    } on PlatformException catch (error) {
      Logs.messages.log('RTC audio: ${error.code}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> setSensitivity(double value) async {
    if (!canSetSensitivity || !value.isFinite) return false;
    final gain = value.clamp(0.0, 1.0);
    if (!await _configure('sensitivity', gain)) return false;
    sensitivity = gain;
    return true;
  }

  Future<bool> toggleIsolation() async {
    if (!canIsolateVoice || !await _configure('isolation', !isolation))
      return false;
    if (Platform.isAndroid) isolation = !isolation;
    return true;
  }

  Future<bool> openPortrait() => _configure('portrait');

  Future<void> dispose() async {
    _closed = true;
    if (canSetSensitivity) await _native.invokeMethod<void>('releaseAudio');
  }
}
