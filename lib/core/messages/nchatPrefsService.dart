import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

enum NChatRoleColorMode { inName, besideName, hidden }

enum NChatOfficialStyle { normal, noTextColor, noBackground, noStyling }

class NChatRoleColorModeCodec {
  NChatRoleColorModeCodec._();

  static String encode(NChatRoleColorMode mode) => mode.name;

  static NChatRoleColorMode decode(String? raw) {
    switch (raw) {
      case 'besideName':
        return NChatRoleColorMode.besideName;
      case 'hidden':
        return NChatRoleColorMode.hidden;
      default:
        return NChatRoleColorMode.inName;
    }
  }
}

class NChatOfficialStyleCodec {
  NChatOfficialStyleCodec._();

  static String encode(NChatOfficialStyle style) => style.name;

  static NChatOfficialStyle decode(String? raw) {
    switch (raw) {
      case 'noTextColor':
        return NChatOfficialStyle.noTextColor;
      case 'noBackground':
        return NChatOfficialStyle.noBackground;
      case 'noStyling':
        return NChatOfficialStyle.noStyling;
      default:
        return NChatOfficialStyle.normal;
    }
  }
}

double _nchatContrast(dynamic raw) {
  double? value;
  if (raw is double) {
    value = raw;
  } else if (raw is int) {
    value = raw.toDouble();
  } else if (raw is num) {
    value = raw.toDouble();
  } else if (raw is String) {
    value = double.tryParse(raw.trim());
  }
  if (value == null || value.isNaN || value.isInfinite) return 1.0;
  return value.clamp(0.5, 1.5).toDouble();
}

class NChatDisplayPrefs {
  final NChatRoleColorMode roleColors;
  final NChatOfficialStyle officialStyle;
  final bool displayNameStyles;
  final double contrast;
  final bool developerMode;
  final bool reduceChatMotion;

  const NChatDisplayPrefs({
    this.roleColors = NChatRoleColorMode.inName,
    this.officialStyle = NChatOfficialStyle.normal,
    this.displayNameStyles = true,
    this.contrast = 1.0,
    this.developerMode = false,
    this.reduceChatMotion = false,
  });

  NChatDisplayPrefs copyWith({
    NChatRoleColorMode? roleColors,
    NChatOfficialStyle? officialStyle,
    bool? displayNameStyles,
    double? contrast,
    bool? developerMode,
    bool? reduceChatMotion,
  }) {
    return NChatDisplayPrefs(
      roleColors: roleColors ?? this.roleColors,
      officialStyle: officialStyle ?? this.officialStyle,
      displayNameStyles: displayNameStyles ?? this.displayNameStyles,
      contrast: contrast == null ? this.contrast : _nchatContrast(contrast),
      developerMode: developerMode ?? this.developerMode,
      reduceChatMotion: reduceChatMotion ?? this.reduceChatMotion,
    );
  }

  Map<String, dynamic> toMap() => {
    'roleColors': NChatRoleColorModeCodec.encode(roleColors),
    'officialStyle': NChatOfficialStyleCodec.encode(officialStyle),
    'displayNameStyles': displayNameStyles,
    'contrast': _nchatContrast(contrast),
    'developerMode': developerMode,
    'reduceChatMotion': reduceChatMotion,
  };

  factory NChatDisplayPrefs.fromMap(Map<dynamic, dynamic> map) {
    return NChatDisplayPrefs(
      roleColors: NChatRoleColorModeCodec.decode(map['roleColors']?.toString()),
      officialStyle: NChatOfficialStyleCodec.decode(
        map['officialStyle']?.toString(),
      ),
      displayNameStyles: map['displayNameStyles'] != false,
      contrast: _nchatContrast(map['contrast']),
      developerMode: map['developerMode'] == true,
      reduceChatMotion: map['reduceChatMotion'] == true,
    );
  }
}

class NChatPrefsService extends ChangeNotifier {
  NChatPrefsService._();

  static final NChatPrefsService instance = NChatPrefsService._();

  static const String _prefsKey = 'nchat_display_prefs';

  NChatDisplayPrefs _prefs = const NChatDisplayPrefs();
  bool _loaded = false;

  NChatDisplayPrefs get prefs => _prefs;
  bool get isLoaded => _loaded;

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> load() async {
    try {
      final box = await _box();
      final local = box.get(_prefsKey);
      if (local is Map) _prefs = NChatDisplayPrefs.fromMap(local);
    } catch (err) {
      Logs.messages.log('[NCHAT] display prefs load failed: $err');
    }
    _loaded = true;
    notifyListeners();
  }

  Future<bool> save(NChatDisplayPrefs next) async {
    final previous = _prefs;
    final normalized = NChatDisplayPrefs.fromMap(next.toMap());
    _prefs = normalized;
    notifyListeners();
    try {
      final box = await _box();
      await box.put(_prefsKey, normalized.toMap());
      return true;
    } catch (err) {
      if (identical(_prefs, normalized)) {
        _prefs = previous;
        notifyListeners();
      }
      Logs.messages.log('[NCHAT] display prefs save failed: $err');
      return false;
    }
  }
}
