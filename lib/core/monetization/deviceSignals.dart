import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/logging.dart';

class DeviceSignals {
  DeviceSignals._();

  static const MethodChannel _channel = MethodChannel('kumaanime.app/utils');
  static Map<String, dynamic>? _cached;

  static Future<Map<String, dynamic>> collect() async {
    if (_cached != null) return _cached!;
    final out = <String, dynamic>{};
    try {
      if (Platform.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        out['physical'] = info.isPhysicalDevice;
        out['model'] = info.model;
        out['brand'] = info.brand;
        out['sdk'] = '${info.version.sdkInt}';
        final id = await _channel.invokeMethod<String>('deviceId');
        if (id != null && id.isNotEmpty) {
          out['idHash'] = hashId(id);
        }
      } else if (Platform.isIOS) {
        final info = await DeviceInfoPlugin().iosInfo;
        out['physical'] = info.isPhysicalDevice;
        out['model'] = info.utsname.machine;
        out['brand'] = 'apple';
        out['sdk'] = info.systemVersion;
        final id = info.identifierForVendor;
        if (id != null && id.isNotEmpty) out['idHash'] = hashId(id);
      }
    } catch (err) {
      Logs.app.log('[DEVICE] signals unavailable: $err');
    }
    _cached = out;
    return out;
  }

  static String hashId(String raw) =>
      sha256.convert(utf8.encode('kumanime-device:$raw')).toString();
}
