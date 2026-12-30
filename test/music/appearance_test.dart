import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/controllers/music_preferences.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'appearance, seek preferences and session opt-out survive reopening Hive',
    () async {
      final dir = await Directory.systemTemp.createTemp('nova-appearance');
      var box = await Hive.openBox('appearance', path: dir.path);
      addTearDown(() async {
        await box.close();
        await dir.delete(recursive: true);
      });
      MusicPreferences load() =>
          MusicPreferences(box, (key, value) => box.put('music.$key', value));
      final prefs = load();
      expect(prefs.resumeSession, isTrue);
      expect(prefs.remainingTime, isTrue);
      prefs
        ..artworkScale = .75
        ..artworkMotion = 0
        ..remainingTime = false
        ..wavySeek = true
        ..resumeSession = false;
      prefs.dispose();
      await box.close();
      box = await Hive.openBox('appearance', path: dir.path);
      final restored = load();
      addTearDown(restored.dispose);
      expect(restored.artworkScale, .75);
      expect(restored.artworkMotion, 0);
      expect(restored.remainingTime, isFalse);
      expect(restored.wavySeek, isTrue);
      expect(restored.resumeSession, isFalse);
      restored.artworkScale = 3;
      expect(restored.artworkScale, 1);
    },
  );

  test('a failed device preference does not replace the last confirmed music settings', () async {
    final dir = await Directory.systemTemp.createTemp('nova-music-rollback');
    final box = await Hive.openBox('rollback', path: dir.path);
    addTearDown(() async {
      await box.close();
      await dir.delete(recursive: true);
    });
    var reject = false;
    final prefs = MusicPreferences(box, (key, value) async {
      if (reject) throw const FileSystemException();
      await box.put('music.$key', value);
    });
    addTearDown(prefs.dispose);
    prefs.artworkScale = .75;
    await box.flush();
    await pumpEventQueue();
    reject = true;
    prefs.artworkScale = .9;
    await pumpEventQueue();
    expect(prefs.artworkScale, .75);
    expect((box.get('music.preferences') as Map)['artworkScale'], .75);
  });

  testWidgets('vinyl rotates only with playback and permitted motion', (
    tester,
  ) async {
    final position = ValueNotifier(0);
    addTearDown(position.dispose);
    Future<void> show({
      bool playing = true,
      bool reduced = false,
      int motion = 1,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.dark),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Center(
              child: MusicArtDesign(
                style: MusicPlayerStyle.vinyl,
                playing: playing,
                size: 160,
                motion: motion,
                position: position,
                duration: 10000,
                title: 'Nova',
                child: const SizedBox.square(dimension: 160),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    double turns() => tester
        .widget<RotationTransition>(
          find.descendant(
            of: find.byType(MusicArtDesign),
            matching: find.byType(RotationTransition),
          ),
        )
        .turns
        .value;
    await show();
    expect(turns(), greaterThan(0));
    final paused = turns();
    await show(playing: false);
    expect(turns(), paused);
    await show(motion: 0);
    expect(turns(), 0);
    await show(motion: 2, reduced: true);
    expect(turns(), 0);
    await show(motion: 2);
    expect(turns(), greaterThan(paused));
  });
}
