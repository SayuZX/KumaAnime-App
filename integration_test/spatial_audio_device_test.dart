import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';

// Dedicated QA device; NOVA_VIDEO_PATH is a device-local unencrypted stereo fixture.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final service = SpatialAudioService.instance;
  const route = String.fromEnvironment('NOVA_AUDIO_ROUTE');
  const video = String.fromEnvironment('NOVA_VIDEO_PATH');
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('nova-sound-qa-');
    final box = await Hive.openBox(HiveBox.kumaanime.boxName, path: dir.path);
    addTearDown(() async {
      await service.stopPreview();
      service.unwatch();
      await box.flush();
      await box.close();
      await dir.delete(recursive: true);
    });
    await service.init();
    service.watch();
  });

  Future<void> expectAudio(
    WidgetTester tester,
    SpatialAudioStatus status,
  ) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await service.refresh();
      if (service.status == status) break;
    }
    expect(
      service.status,
      status,
      reason: '${service.error} / ${service.source}',
    );
    if (status == SpatialAudioStatus.active) {
      if (route.isNotEmpty) expect(service.capabilities.route, route);
      expect(service.capabilities.channels, 2);
      expect(service.capabilities.underruns, lessThan(3));
    }
  }

  testWidgets(
    'live PCM demo, A/B, preset changes and exclusive voice ownership',
    (tester) async {
      await tester.pumpWidget(const SizedBox());
      service.select(SpatialAudioPreset.natural);
      await service.startDemo();
      await expectAudio(tester, SpatialAudioStatus.active);
      service.compareOriginal(true);
      await expectAudio(tester, SpatialAudioStatus.inactive);
      service.compareOriginal(false);
      for (final preset in SpatialAudioPreset.values.skip(1)) {
        service.select(preset);
        await expectAudio(tester, SpatialAudioStatus.active);
      }
      final call = await AudioSessionManager.instance.acquire(AudioUse.call);
      expect(call?.isActive, isTrue);
      expect(service.previewing, isFalse);
      await call!.release();
      await expectAudio(tester, SpatialAudioStatus.inactive);
    },
  );

  if (Platform.isAndroid && video.isNotEmpty) {
    testWidgets(
      'offline Watch decodes stereo, pauses, resumes and bypasses in place',
      (tester) async {
        final player = BetterPlayerWrapper();
        addTearDown(player.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: player.getWidget(),
          ),
        );
        service.select(SpatialAudioPreset.cinema);
        await player.initiateVideo(video, offline: true);
        await player.play();
        await expectAudio(tester, SpatialAudioStatus.active);
        expect(service.source, SpatialSource.localVideo);
        await player.pause();
        await expectAudio(tester, SpatialAudioStatus.inactive);
        await player.play();
        await expectAudio(tester, SpatialAudioStatus.active);
        service.reset();
        await expectAudio(tester, SpatialAudioStatus.inactive);
        expect(player.isPlaying, isTrue);
      },
    );
  }
}
