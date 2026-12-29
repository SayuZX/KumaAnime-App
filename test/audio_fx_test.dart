import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/fx/audioFxProfile.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/audio/fx/ffmpegChainBuilder.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';

void main() {
  group('FxBands', () {
    test('resample preserves flat curve', () {
      final flat = List<double>.filled(10, 0);
      expect(FxBands.resample(flat, 10, 20), everyElement(0));
      expect(FxBands.resample(flat, 10, 15), everyElement(0));
    });

    test('resample roughly preserves a boost region round-trip', () {
      final curve = [0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 6.0, 6.0, 0.0, 0.0];
      final up = FxBands.resample(curve, 10, 20);
      expect(up.length, 20);
      expect(up.reduce((a, b) => a > b ? a : b), closeTo(6, 0.1));
      final back = FxBands.resample(up, 20, 10);
      expect(back[6], closeTo(6, 1.2));
      expect(back[0], closeTo(0, 0.5));
    });
  });

  group('AudioFxSettings.fromMap', () {
    test('sanitizes hostile data', () {
      final s = AudioFxSettings.fromMap({
        'bandCount': 99,
        'bandGainsDb': [99.0, -99.0],
        'preampDb': 40.0,
        'virtualizerStrength': 7.0,
        'dialogueEnhance': -3.0,
      });
      expect(s.bandCount, 10);
      expect(s.bandGainsDb.length, 10);
      expect(s.bandGainsDb[0], 12.0);
      expect(s.bandGainsDb[1], -12.0);
      expect(s.preampDb, 12.0);
      expect(s.virtualizerStrength, 1.0);
      expect(s.dialogueEnhance, 0.0);
    });

    test('round-trips through toMap', () {
      final original = AudioFxSettings.defaults.copyWith(
        enabled: true,
        profileId: 'movie',
        preampDb: -3.5,
        virtualizerStrength: 0.5,
      );
      final restored = AudioFxSettings.fromMap(original.toMap());
      expect(restored.enabled, true);
      expect(restored.profileId, 'movie');
      expect(restored.preampDb, -3.5);
      expect(restored.virtualizerStrength, 0.5);
    });
  });

  group('buildAvfilterChain', () {
    test('disabled settings produce empty chain', () {
      expect(buildAvfilterChain(AudioFxSettings.defaults), '');
      final enabledFlat = AudioFxSettings.defaults.copyWith(enabled: true);
      expect(buildAvfilterChain(enabledFlat), '');
    });

    test('single band boost emits equalizer and compensation', () {
      final gains = List<double>.filled(10, 0)..[0] = 6;
      final s =
          AudioFxSettings.defaults.copyWith(enabled: true, bandGainsDb: gains);
      final chain = buildAvfilterChain(s);
      expect(chain, contains('equalizer=f=31:t=q:w=1.41:g=6.00'));
      expect(chain, contains('volume=-3.00dB'));
    });

    test('preamp emits volume stage', () {
      final s = AudioFxSettings.defaults.copyWith(enabled: true, preampDb: 4);
      expect(buildAvfilterChain(s), startsWith('volume=4.00dB'));
    });

    test('virtualizer emits stereo guard and pan matrix', () {
      final s = AudioFxSettings.defaults
          .copyWith(enabled: true, virtualizerStrength: 1);
      final chain = buildAvfilterChain(s);
      expect(chain, contains('aformat=channel_layouts=stereo'));
      expect(chain, contains('pan=stereo|FL='));
      expect(chain, isNot(contains('--')));
      expect(chain, isNot(contains('+-')));
    });

    test('dialogue emits speech-band shaping', () {
      final s =
          AudioFxSettings.defaults.copyWith(enabled: true, dialogueEnhance: 1);
      final chain = buildAvfilterChain(s);
      expect(chain, contains('equalizer=f=2200'));
      expect(chain, contains('equalizer=f=3800'));
    });

    test('chain alphabet stays avfilter-safe', () {
      final gains = List<double>.filled(20, 0)
        ..[3] = -8.5
        ..[15] = 11.2;
      final s = AudioFxSettings.defaults.copyWith(
        enabled: true,
        bandCount: 20,
        bandGainsDb: gains,
        preampDb: -2.3,
        virtualizerStrength: 0.4,
        dialogueEnhance: 0.7,
      );
      final chain = buildAvfilterChain(s);
      expect(RegExp(r'^[a-zA-Z0-9=:.,|*+_-]+$').hasMatch(chain), true,
          reason: 'unexpected characters in: $chain');
    });
  });

  group('AudioFxProfile', () {
    test('custom profile round-trips', () {
      final s =
          AudioFxSettings.defaults.copyWith(preampDb: 2, dialogueEnhance: 0.4);
      final p = AudioFxProfile.fromSettings('custom_1', 'Night', s);
      final restored = AudioFxProfile.fromMap(p.toMap());
      expect(restored.id, 'custom_1');
      expect(restored.customName, 'Night');
      expect(restored.preampDb, 2);
      expect(restored.dialogueEnhance, 0.4);
      expect(restored.isBuiltIn, false);
    });
  });

  group('deriveContentKind', () {
    test('movie flags win', () {
      expect(deriveContentKind(isMovie: true), ContentKind.movie);
      expect(deriveContentKind(databaseType: 'MOVIE'), ContentKind.movie);
      expect(deriveContentKind(databaseType: 'Movie'), ContentKind.movie);
    });

    test('music genre and type detected', () {
      expect(deriveContentKind(databaseType: 'MUSIC'), ContentKind.music);
      expect(deriveContentKind(databaseType: 'TV', genres: ['Action', 'Music']),
          ContentKind.music);
    });

    test('defaults to anime', () {
      expect(deriveContentKind(databaseType: 'TV'), ContentKind.anime);
      expect(deriveContentKind(), ContentKind.anime);
    });
  });
}
