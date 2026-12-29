class ProfileEffectSettings {
  static const maxSeconds = 3;
  static const maxDuration = Duration(seconds: maxSeconds);
  final int seconds;
  final double intensity;
  final bool parallax;
  final bool reducedMotion;
  final bool keepFrame;

  const ProfileEffectSettings({
    int seconds = maxSeconds,
    this.intensity = 1,
    this.parallax = true,
    this.reducedMotion = false,
    this.keepFrame = true,
  }) : seconds = seconds < 1 ? 1 : (seconds > maxSeconds ? maxSeconds : seconds);

  ProfileEffectSettings copyWith({
    int? seconds,
    double? intensity,
    bool? parallax,
    bool? reducedMotion,
    bool? keepFrame,
  }) => ProfileEffectSettings(
    seconds: seconds ?? this.seconds,
    intensity: intensity ?? this.intensity,
    parallax: parallax ?? this.parallax,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    keepFrame: keepFrame ?? this.keepFrame,
  );

  Map<String, dynamic> toMap() => {
    'seconds': seconds,
    'intensity': intensity,
    'parallax': parallax,
    'reducedMotion': reducedMotion,
    'keepFrame': keepFrame,
  };

  factory ProfileEffectSettings.fromMap(Object? value) {
    const defaults = ProfileEffectSettings();
    if (value is! Map) return defaults;
    final seconds = value['seconds'];
    final intensity = value['intensity'];
    final parallax = value['parallax'];
    final reducedMotion = value['reducedMotion'];
    final keepFrame = value['keepFrame'];
    return ProfileEffectSettings(
      seconds: seconds is int ? seconds : defaults.seconds,
      intensity: intensity is num && intensity.isFinite
          ? intensity.clamp(0, 1).toDouble()
          : defaults.intensity,
      parallax: parallax is bool ? parallax : defaults.parallax,
      reducedMotion: reducedMotion is bool
          ? reducedMotion
          : defaults.reducedMotion,
      keepFrame: keepFrame is bool ? keepFrame : defaults.keepFrame,
    );
  }
}
