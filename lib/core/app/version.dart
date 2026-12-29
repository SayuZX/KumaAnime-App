import 'package:kumaanime/core/update/models/version.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AppVersion {
  AppVersion._(this.release);

  final VersionManager release;
  String get version => release.displayVersion;
  String get buildNumber => release.build;
  String get buildDate => formatBuildDate(buildNumber);
  String get channel => VersionManager.channel;
  static VersionManager? get current => _instance?.release;

  static AppVersion? _instance;

  static AppVersion get instance {
    if (_instance != null) {
      return _instance!;
    } else {
      throw Exception("AppVersion has not yet been initialised.");
    }
  }

  static Future<void> init() async {
    final info = await PackageInfo.fromPlatform();
    _instance = AppVersion._(
      VersionManager.fromPackage(info.version, info.buildNumber),
    );
  }

  static String formatBuildDate(String buildNum) {
    if (buildNum.length >= 8 && RegExp(r'^\d{8}').hasMatch(buildNum)) {
      final s = buildNum.substring(0, 8);
      return "${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)}";
    }
    return '—';
  }

  /// Codename
  final String nickname = 'Moonrise';

  /// Color code
  final colorCode = [
    Color.fromARGB(255, 60, 66, 87),
    Color.fromARGB(255, 78, 64, 85),
  ];
}
