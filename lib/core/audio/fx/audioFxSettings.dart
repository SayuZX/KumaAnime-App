import 'dart:math' as math;

class FxBands {
  static const List<double> bands10 = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

  static const List<double> bands15 = [
    25, 40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000
  ];

  static const List<double> bands20 = [
    31, 44, 63, 88, 125, 180, 250, 355, 500, 710,
    1000, 1400, 2000, 2800, 4000, 5600, 8000, 11300, 16000, 20000
  ];

  static const List<int> supportedCounts = [10, 15, 20];

  static List<double> centersFor(int count) {
    switch (count) {
      case 15:
        return bands15;
      case 20:
        return bands20;
      default:
        return bands10;
    }
  }

  static double qFor(int count) {
    switch (count) {
      case 15:
        return 2.14;
      case 20:
        return 2.87;
      default:
        return 1.41;
    }
  }

  static List<double> resample(List<double> gains, int fromCount, int toCount) {
    final from = centersFor(fromCount);
    final to = centersFor(toCount);
    if (gains.length != from.length) {
      final fixed = List<double>.filled(from.length, 0);
      for (int i = 0; i < from.length && i < gains.length; i++) {
        fixed[i] = gains[i];
      }
      gains = fixed;
    }
    if (fromCount == toCount) return List<double>.from(gains);

    return to.map((freq) {
      final logF = math.log(freq);
      if (logF <= math.log(from.first)) return gains.first;
      if (logF >= math.log(from.last)) return gains.last;
      for (int i = 0; i < from.length - 1; i++) {
        final lo = math.log(from[i]);
        final hi = math.log(from[i + 1]);
        if (logF >= lo && logF <= hi) {
          final t = (logF - lo) / (hi - lo);
          return gains[i] + (gains[i + 1] - gains[i]) * t;
        }
      }
      return gains.last;
    }).toList();
  }

  static String labelFor(double freq) {
    if (freq >= 1000) {
      final k = freq / 1000;
      return k == k.roundToDouble() ? '${k.round()}k' : '${k.toStringAsFixed(1)}k';
    }
    return freq.round().toString();
  }
}

class AudioFxSettings {
  final bool enabled;
  final String profileId;
  final int bandCount;
  final List<double> bandGainsDb;
  final double preampDb;
  final double virtualizerStrength;
  final double dialogueEnhance;

  const AudioFxSettings({
    required this.enabled,
    required this.profileId,
    required this.bandCount,
    required this.bandGainsDb,
    required this.preampDb,
    required this.virtualizerStrength,
    required this.dialogueEnhance,
  });

  static AudioFxSettings get defaults => AudioFxSettings(
        enabled: false,
        profileId: 'flat',
        bandCount: 10,
        bandGainsDb: List<double>.filled(10, 0),
        preampDb: 0,
        virtualizerStrength: 0,
        dialogueEnhance: 0,
      );

  AudioFxSettings copyWith({
    bool? enabled,
    String? profileId,
    int? bandCount,
    List<double>? bandGainsDb,
    double? preampDb,
    double? virtualizerStrength,
    double? dialogueEnhance,
  }) {
    return AudioFxSettings(
      enabled: enabled ?? this.enabled,
      profileId: profileId ?? this.profileId,
      bandCount: bandCount ?? this.bandCount,
      bandGainsDb: bandGainsDb ?? List<double>.from(this.bandGainsDb),
      preampDb: preampDb ?? this.preampDb,
      virtualizerStrength: virtualizerStrength ?? this.virtualizerStrength,
      dialogueEnhance: dialogueEnhance ?? this.dialogueEnhance,
    );
  }

  bool get hasAudibleEffect {
    if (!enabled) return false;
    return preampDb.abs() >= 0.05 ||
        virtualizerStrength > 0.01 ||
        dialogueEnhance > 0.01 ||
        bandGainsDb.any((g) => g.abs() >= 0.05);
  }

  Map<String, dynamic> toMap() => {
        'enabled': enabled,
        'profileId': profileId,
        'bandCount': bandCount,
        'bandGainsDb': bandGainsDb,
        'preampDb': preampDb,
        'virtualizerStrength': virtualizerStrength,
        'dialogueEnhance': dialogueEnhance,
      };

  factory AudioFxSettings.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return defaults;

    int bandCount = (map['bandCount'] as num?)?.toInt() ?? 10;
    if (!FxBands.supportedCounts.contains(bandCount)) bandCount = 10;

    final rawGains = (map['bandGainsDb'] as List?)
            ?.map((e) => ((e as num?)?.toDouble() ?? 0).clamp(-12.0, 12.0).toDouble())
            .toList() ??
        <double>[];
    final gains = List<double>.filled(bandCount, 0);
    for (int i = 0; i < bandCount && i < rawGains.length; i++) {
      gains[i] = rawGains[i];
    }

    return AudioFxSettings(
      enabled: map['enabled'] == true,
      profileId: (map['profileId'] as String?) ?? 'flat',
      bandCount: bandCount,
      bandGainsDb: gains,
      preampDb: ((map['preampDb'] as num?)?.toDouble() ?? 0).clamp(-12.0, 12.0).toDouble(),
      virtualizerStrength:
          ((map['virtualizerStrength'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0).toDouble(),
      dialogueEnhance:
          ((map['dialogueEnhance'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0).toDouble(),
    );
  }
}
