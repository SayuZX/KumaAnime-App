import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/env.dart';
import 'package:kumaanime/core/app/kumaHiddenAssets.dart';
import 'package:kumaanime/core/app/kumaSecureAssetBundle.dart';
import 'package:kumaanime/core/app/logging.dart';

class RuntimeKeys {
  RuntimeKeys._();

  static const _assetPath = 'assets/config/keys.json';

  static Map<String, String> _values = const {};
  static Future<void>? _loading;
  static bool _assetMissing = false;

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    Map<String, dynamic>? tryJson(String raw) {
      try {
        final d = jsonDecode(raw);
        if (d is Map) return d.map((k, v) => MapEntry(k.toString(), v));
        return null;
      } catch (_) {
        return null;
      }
    }

    try {
      final bytes = KumaHiddenAssets.loadSync(_assetPath);
      if (bytes != null && bytes.isNotEmpty) {
        final m = tryJson(utf8.decode(bytes));
        if (m != null) {
          _values = m.map(
            (k, v) => MapEntry(k.toString(), (v ?? '').toString()),
          );
          return;
        }
      }
    } catch (_) {}

    try {
      final bundle = KumaSecureAssetBundle();
      final raw = await bundle.loadString(_assetPath);
      final m = tryJson(raw);
      if (m != null && m.isNotEmpty) {
        _values = m.map((k, v) => MapEntry(k.toString(), (v ?? '').toString()));
        return;
      }
    } catch (_) {}

    try {
      final raw = await rootBundle.loadString(_assetPath);
      final m = tryJson(raw);
      if (m != null && m.isNotEmpty) {
        _values = m.map((k, v) => MapEntry(k.toString(), (v ?? '').toString()));
        return;
      }
    } catch (err) {
      _assetMissing = true;
      Logs.app.log(
        'Optional runtime configuration unavailable: ${err.runtimeType}',
      );
    }
  }

  static String _of(String name, String compiledEnv) {
    if (compiledEnv.trim().isNotEmpty) return compiledEnv.trim();
    return (_values[name] ?? '').trim();
  }

  static String get telegramBotToken =>
      _of('TELEGRAM_BOT_TOKEN', KumaAnimeEnvironment.telegramBotToken);
  static String get tenorApiKey =>
      _of('TENOR_API_KEY', KumaAnimeEnvironment.tenorApiKey);
  static String get giphyApiKey =>
      _of('GIPHY_API_KEY', const String.fromEnvironment('GIPHY_API_KEY'));
  static String get youtubeApiKey =>
      _of('YOUTUBE_API_KEY', const String.fromEnvironment('YOUTUBE_API_KEY'));
  static String get cloudinaryCloudName => _of(
    'CLOUDINARY_CLOUD_NAME',
    const String.fromEnvironment('CLOUDINARY_CLOUD_NAME'),
  );
  static String get cloudinaryUploadPreset => _of(
    'CLOUDINARY_UPLOAD_PRESET',
    const String.fromEnvironment('CLOUDINARY_UPLOAD_PRESET'),
  );
  static String get uploadcarePublicKey => _of(
    'UPLOADCARE_PUBLIC_KEY',
    const String.fromEnvironment('UPLOADCARE_PUBLIC_KEY'),
  );
  static String get driveUploadUrl =>
      _of('DRIVE_UPLOAD_URL', const String.fromEnvironment('DRIVE_UPLOAD_URL'));
  static String get driveUploadToken => _of(
    'DRIVE_UPLOAD_TOKEN',
    const String.fromEnvironment('DRIVE_UPLOAD_TOKEN'),
  );
  static String get turnUrls =>
      _of('TURN_URLS', const String.fromEnvironment('TURN_URLS'));
  static String get turnUsername =>
      _of('TURN_USERNAME', const String.fromEnvironment('TURN_USERNAME'));
  static String get turnCredential =>
      _of('TURN_CREDENTIAL', const String.fromEnvironment('TURN_CREDENTIAL'));
  static bool get hasSecretsBundled => !_assetMissing;
}
