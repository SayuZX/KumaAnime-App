import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('kumaanime.app/utils');

/// Android owns PiP entry and exit, including OS-driven home and restore.
final _pipEvents = StreamController<bool>.broadcast(
  onListen: () => _channel.setMethodCallHandler(_handlePlayerEvent),
  onCancel: () => _channel.setMethodCallHandler(null),
);

Future<void> _handlePlayerEvent(MethodCall call) async {
  if (call.method == 'onPipChanged') _pipEvents.add(call.arguments == true);
}

Stream<bool> get pipChanges => _pipEvents.stream;

Future<void> showSystemBars() async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod('showSystemBars');
  } catch (_) {}
}

Future<void> hideSystemBars() async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod('hideSystemBars');
  } catch (_) {}
}

Future<bool> openCastSettings() async {
  try {
    return await _channel.invokeMethod<bool>('openCastSettings') == true;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<bool> enterPip() async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod('enterPip');
    return ok == true;
  } catch (_) {
    return false;
  }
}

Future<void> setPipAutoEnterEnabled(bool enabled, {int numerator = 16, int denominator = 9}) async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod('setPipAutoEnterEnabled', {
      'enabled': enabled,
      'numerator': numerator,
      'denominator': denominator,
    });
  } catch (_) {}
}

