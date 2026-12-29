import 'dart:math' as math;

import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';

String _num(double v) => v.toStringAsFixed(2);

String _signed(double v) => v < 0 ? _num(v) : '+${_num(v)}';

String buildAvfilterChain(AudioFxSettings s) {
  if (!s.hasAudibleEffect) return '';

  final stages = <String>[];

  if (s.preampDb.abs() >= 0.05) {
    stages.add('volume=${_num(s.preampDb)}dB');
  }

  final centers = FxBands.centersFor(s.bandCount);
  final q = FxBands.qFor(s.bandCount);
  double maxBoost = 0;
  for (int i = 0; i < s.bandCount && i < s.bandGainsDb.length; i++) {
    final g = s.bandGainsDb[i];
    if (g.abs() < 0.05) continue;
    if (g > maxBoost) maxBoost = g;
    stages.add('equalizer=f=${centers[i].round()}:t=q:w=${_num(q)}:g=${_num(g)}');
  }

  final d = s.dialogueEnhance;
  if (d > 0.01) {
    stages.add('equalizer=f=300:t=q:w=1.00:g=${_num(-1.5 * d)}');
    stages.add('equalizer=f=2200:t=q:w=1.00:g=${_num(3.5 * d)}');
    stages.add('equalizer=f=3800:t=q:w=1.20:g=${_num(2.5 * d)}');
    maxBoost = math.max(maxBoost, 3.5 * d);
  }

  final v = s.virtualizerStrength;
  if (v > 0.01) {
    final w = 1 + v;
    final c = 1 / (1 + 0.55 * v);
    final a = c * (1 + w) / 2;
    final b = c * (1 - w) / 2;
    stages.add('aformat=channel_layouts=stereo');
    stages.add(
        'pan=stereo|FL=${_num(a)}*FL${_signed(b)}*FR|FR=${_num(b)}*FL${_signed(a)}*FR');
  }

  if (maxBoost > 0.2) {
    stages.add('volume=${_num(-0.5 * maxBoost)}dB');
  }

  if (stages.isEmpty) return '';
  return stages.join(',');
}
