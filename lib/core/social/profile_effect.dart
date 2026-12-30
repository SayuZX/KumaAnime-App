class ProfileEffectSettings {
  static const minSeconds = 2;
  static const maxSeconds = 6;
  static const maxDuration = Duration(seconds: maxSeconds);
  final int seconds;
  final double intensity;
  final bool parallax;
  final bool reducedMotion;

  const ProfileEffectSettings({
    int seconds = maxSeconds,
    this.intensity = 1,
    this.parallax = true,
    this.reducedMotion = false,
  }) : seconds = seconds < minSeconds
           ? minSeconds
           : seconds > maxSeconds
           ? maxSeconds
           : seconds;

  ProfileEffectSettings copyWith({
    int? seconds,
    double? intensity,
    bool? parallax,
    bool? reducedMotion,
  }) => ProfileEffectSettings(
    seconds: seconds ?? this.seconds,
    intensity: intensity ?? this.intensity,
    parallax: parallax ?? this.parallax,
    reducedMotion: reducedMotion ?? this.reducedMotion,
  );

  Map<String, dynamic> toMap() => {
    'seconds': seconds,
    'intensity': intensity,
    'parallax': parallax,
    'reducedMotion': reducedMotion,
    // Existing clients and the gateway expect the five-field wire format.
    'keepFrame': false,
  };

  factory ProfileEffectSettings.fromMap(Object? value) {
    const defaults = ProfileEffectSettings();
    if (value is! Map) return defaults;
    final seconds = value['seconds'];
    final intensity = value['intensity'];
    final parallax = value['parallax'];
    final reducedMotion = value['reducedMotion'];
    return ProfileEffectSettings(
      seconds: seconds is int ? seconds : defaults.seconds,
      intensity: intensity is num && intensity.isFinite
          ? intensity.clamp(0, 1).toDouble()
          : defaults.intensity,
      parallax: parallax is bool ? parallax : defaults.parallax,
      reducedMotion: reducedMotion is bool
          ? reducedMotion
          : defaults.reducedMotion,
    );
  }
}
