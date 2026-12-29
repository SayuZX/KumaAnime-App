import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';

class AudioFxProfile {
  final String id;
  final String? customName;
  final bool isBuiltIn;
  final int bandCount;
  final List<double> bandGainsDb;
  final double preampDb;
  final double virtualizerStrength;
  final double dialogueEnhance;

  const AudioFxProfile({
    required this.id,
    this.customName,
    required this.isBuiltIn,
    required this.bandCount,
    required this.bandGainsDb,
    required this.preampDb,
    required this.virtualizerStrength,
    required this.dialogueEnhance,
  });

  static const List<AudioFxProfile> builtIns = [
    AudioFxProfile(
      id: 'flat',
      isBuiltIn: true,
      bandCount: 10,
      bandGainsDb: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      preampDb: 0,
      virtualizerStrength: 0,
      dialogueEnhance: 0,
    ),
    AudioFxProfile(
      id: 'anime',
      isBuiltIn: true,
      bandCount: 10,
      bandGainsDb: [1, 1, 0, -1, -1, 1.5, 3, 3.5, 2, 1],
      preampDb: 0,
      virtualizerStrength: 0,
      dialogueEnhance: 0.35,
    ),
    AudioFxProfile(
      id: 'movie',
      isBuiltIn: true,
      bandCount: 10,
      bandGainsDb: [4, 3, 1, 0, -1, 0, 1, 2, 3, 3.5],
      preampDb: 0,
      virtualizerStrength: 0.5,
      dialogueEnhance: 0.3,
    ),
    AudioFxProfile(
      id: 'music',
      isBuiltIn: true,
      bandCount: 10,
      bandGainsDb: [3, 2, 1, 0, -0.5, 0, 1, 2, 3, 3.5],
      preampDb: 0,
      virtualizerStrength: 0.2,
      dialogueEnhance: 0,
    ),
    AudioFxProfile(
      id: 'game',
      isBuiltIn: true,
      bandCount: 10,
      bandGainsDb: [3.5, 2.5, 0, -1, 0, 1, 2.5, 3.5, 3, 2],
      preampDb: 0,
      virtualizerStrength: 0.6,
      dialogueEnhance: 0,
    ),
    AudioFxProfile(
      id: 'voice',
      isBuiltIn: true,
      bandCount: 10,
      bandGainsDb: [-3, -2, 0, 1, 3, 4, 4, 3, 1, -1],
      preampDb: 0,
      virtualizerStrength: 0,
      dialogueEnhance: 0.6,
    ),
  ];

  static AudioFxProfile? builtInById(String id) {
    for (final p in builtIns) {
      if (p.id == id) return p;
    }
    return null;
  }

  factory AudioFxProfile.fromSettings(String id, String name, AudioFxSettings s) {
    return AudioFxProfile(
      id: id,
      customName: name,
      isBuiltIn: false,
      bandCount: s.bandCount,
      bandGainsDb: List<double>.from(s.bandGainsDb),
      preampDb: s.preampDb,
      virtualizerStrength: s.virtualizerStrength,
      dialogueEnhance: s.dialogueEnhance,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'customName': customName,
        'bandCount': bandCount,
        'bandGainsDb': bandGainsDb,
        'preampDb': preampDb,
        'virtualizerStrength': virtualizerStrength,
        'dialogueEnhance': dialogueEnhance,
      };

  factory AudioFxProfile.fromMap(Map<dynamic, dynamic> map) {
    final parsed = AudioFxSettings.fromMap({
      'enabled': true,
      'profileId': map['id'],
      'bandCount': map['bandCount'],
      'bandGainsDb': map['bandGainsDb'],
      'preampDb': map['preampDb'],
      'virtualizerStrength': map['virtualizerStrength'],
      'dialogueEnhance': map['dialogueEnhance'],
    });
    return AudioFxProfile(
      id: (map['id'] as String?) ?? DateTime.now().millisecondsSinceEpoch.toString(),
      customName: map['customName'] as String?,
      isBuiltIn: false,
      bandCount: parsed.bandCount,
      bandGainsDb: parsed.bandGainsDb,
      preampDb: parsed.preampDb,
      virtualizerStrength: parsed.virtualizerStrength,
      dialogueEnhance: parsed.dialogueEnhance,
    );
  }
}
