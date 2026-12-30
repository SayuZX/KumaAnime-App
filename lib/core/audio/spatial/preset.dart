enum SpatialParameter {
  intensity(0, 1, 100),
  width(0, 1.6, 160),
  room(0, 1, 100),
  reverb(0, .35, 35),
  angle(15, 75, 60),
  distance(.5, 4, 35),
  gain(-12, 3, 30),
  profile(0, 2, 2);

  const SpatialParameter(this.min, this.max, this.divisions);
  final double min, max;
  final int divisions;

  double sanitize(double v) => this == profile
      ? v.clamp(min, max).roundToDouble()
      : v.clamp(min, max).toDouble();
}

/// ABI order: intensity, mid/side width, room, wet send, azimuth, metres,
/// output dB and headphone tilt. Values are immutable across observers.
class SpatialSettings {
  const SpatialSettings._(this.values);
  final List<double> values;
  double operator [](SpatialParameter parameter) => values[parameter.index];
  bool get enabled => values.first > 0;

  SpatialSettings change(SpatialParameter parameter, double value) {
    if (!value.isFinite) return this;
    final next = parameter.sanitize(value);
    if (this[parameter] == next) return this;
    return SpatialSettings._(
      List.unmodifiable(List<double>.of(values)..[parameter.index] = next),
    );
  }

  static SpatialSettings? decode(Object? input) {
    if (input is! List || input.length != SpatialParameter.values.length)
      return null;
    final values = <double>[];
    for (final parameter in SpatialParameter.values) {
      final value = input[parameter.index];
      if (value is! num || !value.isFinite) return null;
      values.add(parameter.sanitize(value.toDouble()));
    }
    return SpatialSettings._(List.unmodifiable(values));
  }
}

enum SpatialAudioPreset {
  off(SpatialSettings._([0, 1, 0, 0, 30, 1, 0, 0])),
  natural(SpatialSettings._([.28, 1, .2, .025, 25, 1, 0, 0])),
  studio(SpatialSettings._([.48, 1.04, .15, .035, 32, .9, -.5, 0])),
  music(SpatialSettings._([.6, 1.12, .38, .07, 40, 1.1, -.5, 0])),
  cinema(SpatialSettings._([.72, 1.18, .75, .17, 52, 1.6, -.5, 0])),
  concert(SpatialSettings._([.8, 1.3, .95, .24, 63, 2.1, 0, 0])),
  gaming(SpatialSettings._([.86, 1.12, 0, 0, 57, .85, -1, 0])),
  custom(SpatialSettings._([.5, 1, .3, .05, 35, 1, 0, 0]));

  const SpatialAudioPreset(this.settings);
  final SpatialSettings settings;
}
