import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/logging.dart';

enum VoiceOutput { automatic, speaker, earpiece, bluetooth }

final class VoiceOutputUnavailable implements Exception {}

final class VoiceNoteOutput {
  VoiceNoteOutput(this.onLost);

  final VoidCallback onLost;
  static const _channel = MethodChannel('app.kumaanime/voice-note');
  static bool get supported => Platform.isAndroid || Platform.isIOS;
  bool _active = false;

  static Future<bool> allowBluetooth() async {
    if (!Platform.isAndroid ||
        (await DeviceInfoPlugin().androidInfo).version.sdkInt < 31)
      return true;
    return (await Permission.bluetoothConnect.request()).isGranted;
  }

  static Future<List<VoiceOutput>> available() async {
    if (!supported) return const [VoiceOutput.automatic];
    final names = await _channel.invokeListMethod<String>('outputs');
    return [
      VoiceOutput.automatic,
      for (final route in VoiceOutput.values)
        if (names?.contains(route.name) == true) route,
    ];
  }

  Future<void> activate(AudioPlayer player, VoiceOutput output) async {
    if (!supported) return;
    if (Platform.isAndroid) {
      final explicit = output != VoiceOutput.automatic;
      await player.setAudioContext(
        AudioContext(
          android: AudioContextAndroid(
            audioFocus: AndroidAudioFocus.none,
            audioMode: explicit
                ? AndroidAudioMode.inCommunication
                : AndroidAudioMode.normal,
            contentType: AndroidContentType.speech,
            usageType: explicit
                ? AndroidUsageType.voiceCommunication
                : AndroidUsageType.media,
            isSpeakerphoneOn: output == VoiceOutput.speaker,
          ),
        ),
      );
    }
    _active = true;
    _channel.setMethodCallHandler((method) async {
      if (method.method == 'lost' && _active) onLost();
    });
    try {
      if (await _channel.invokeMethod<bool>('activate', output.name) != true) {
        throw VoiceOutputUnavailable();
      }
    } on PlatformException {
      throw VoiceOutputUnavailable();
    }
  }

  Future<void> release() async {
    if (!_active) return;
    _active = false;
    _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<void>('release');
    } on PlatformException catch (error) {
      Logs.messages.log('Voice output release: ${error.code}');
    }
  }
}
