import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/models/audio_device.dart';
import 'package:kumaanime/core/audio/repositories/audio_repository.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/bottomSheets/audioOutputSheet.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'nova_capture.dart';

class _Outputs implements AudioRepository {
  final initial = Completer<List<AudioDevice>>();
  final events = StreamController<List<AudioDevice>>.broadcast(sync: true);
  @override
  Future<List<AudioDevice>> getAudioDevices() => initial.future;
  @override
  Stream<List<AudioDevice>> watchAudioDevices() => events.stream;
  @override
  Future<AudioDevice?> getDefaultAudioDevice() async => speaker;
  @override
  void dispose() => events.close();
}

class _Player extends Fake implements FvpWrapper {
  final routes = <String>[];
  @override
  void setAudioDevice(String endpointId) => routes.add(endpointId);
  @override
  void resetAudioState() {}
  @override
  void resetDecoders() {}
  @override
  void setAudioSyncDelay(int delayMs) {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  void setMute(bool mute) {}
}

const speaker = AudioDevice(
  id: 'speakers',
  name: 'Built-in speakers',
  type: AudioDeviceType.speaker,
  status: AudioDeviceStatus.defaultDevice,
  isDefault: true,
);
const headset = AudioDevice(
  id: 'bt-headset',
  name: 'Bluetooth Headphones',
  type: AudioDeviceType.bluetooth,
  status: AudioDeviceStatus.connected,
);
const detached = AudioDevice(
  id: 'bt-headset',
  name: 'Bluetooth Headphones',
  type: AudioDeviceType.bluetooth,
  status: AudioDeviceStatus.disconnected,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNovaFonts);
  late _Outputs repo;
  late _Player player;
  late AudioProvider provider;
  setUp(() async {
    final box = await Hive.openBox(
      HiveBox.kumaanime.boxName,
      bytes: Uint8List(0),
    );
    await box.put(HiveKey.settings.name, {
      'audioOutputDevice': r'SWD\MMDEVAPI\BT-HEADSET',
      'autoFollowDefaultAudioDevice': false,
    });
    currentUserSettings = await Settings().getSettings();
    repo = _Outputs();
    player = _Player();
    provider = AudioProvider(repository: repo)..attachPlayer(player);
  });
  tearDown(() async {
    if (!repo.events.isClosed) provider.dispose();
    currentUserSettings = null;
    await Hive.close();
  });

  testWidgets(
    'manual endpoint survives fallback, late initial scan, empty list and duplicate scans',
    (tester) async {
      expect(
        AudioDevice.parseType('BT Headphones', ''),
        AudioDeviceType.bluetooth,
      );
      expect(
        AudioDevice.parseType('Headset', r'BTHENUM\1'),
        AudioDeviceType.bluetooth,
      );
      expect(
        AudioDevice.parseType('Subtle speakers', ''),
        AudioDeviceType.speaker,
      );
      var changes = 0;
      provider.addListener(() => changes++);
      repo.events.add([headset, speaker]);
      expect(provider.selectedDevice, headset);
      expect(player.routes.last, headset.id);
      repo.initial.complete([speaker]);
      await tester.pump();
      repo.events.add([headset, speaker]);
      expect(changes, 1);
      repo.events.add([detached, speaker]);
      await provider.selectDevice(headset);
      expect(provider.selectedDevice, speaker);
      expect(player.routes.last, speaker.id);
      expect(provider.isAutoFollowDefault, isFalse);
      expect(
        (await Settings().getSettings()).audioOutputDevice,
        r'SWD\MMDEVAPI\BT-HEADSET',
      );
      repo.events.add([detached]);
      expect(provider.selectedDevice, isNull);
      repo.events.add([]);
      expect(player.routes.last, 'default');
      repo.events.add([headset, speaker]);
      expect(player.routes.last, headset.id);
      await provider.setAutoFollowDefault(true);
      expect(provider.selectedDevice, speaker);
      await provider.setAutoFollowDefault(false);
      expect(provider.selectedDevice, headset);
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  testWidgets(
    'output sheet ignores a disconnected target and saves the restored device ID',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(520, 960);
      addTearDown(tester.view.reset);
      repo.events.add([speaker, detached]);
      await provider.setAutoFollowDefault(true);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(AppColors.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: provider),
                ChangeNotifierProvider.value(value: AudioFxService.instance),
              ],
              child: const AudioOutputSheet(),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text(headset.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(headset.name));
      await tester.pump();
      expect(provider.selectedDevice, speaker);
      expect(provider.isAutoFollowDefault, isTrue);
      await captureNova(tester, 'audio-disconnected');
      repo.events.add([speaker, headset]);
      await tester.pump();
      await tester.tap(find.text(headset.name));
      await tester.pumpAndSettle();
      expect(provider.selectedDevice, headset);
      expect((await Settings().getSettings()).audioOutputDevice, headset.id);
      expect(player.routes.last, headset.id);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a device scan finishing after the player closes cannot reroute playback',
    (tester) async {
      provider.dispose();
      repo.initial.complete([headset]);
      await tester.pump();
      expect(player.routes, ['default']);
      expect(repo.events.hasListener, isFalse);
    },
  );
}
