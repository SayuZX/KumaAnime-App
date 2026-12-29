import 'dart:io';

import 'package:cronet_http/cronet_http.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/logging.dart';

class NativeHttpClient {
  NativeHttpClient._();

  static http.Client? _client;
  static bool _native = false;
  static bool _tried = false;

  static http.Client get instance {
    if (_client != null) return _client!;
    if (!_tried) {
      _tried = true;
      if (Platform.isAndroid) {
        try {
          final engine = CronetEngine.build(
            cacheMode: CacheMode.memory,
            cacheMaxSize: 4 * 1024 * 1024,
            userAgent:
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36',
          );
          _client = CronetClient.fromCronetEngine(engine, closeEngine: true);
          _native = true;
          Logs.app.log("<HTTP> cronet engine ready (native TLS)");
        } catch (err) {
          Logs.app.log("<HTTP> cronet build failed, trying default: $err");
          try {
            _client = CronetClient.defaultCronetEngine();
            _native = true;
            Logs.app.log("<HTTP> cronet default engine ready");
          } catch (err2) {
            Logs.app.log("<HTTP> cronet unavailable, falling back to dart: $err2");
          }
        }
      }
    }
    return _client ??= http.Client();
  }

  static bool get isNative => _native;
}
