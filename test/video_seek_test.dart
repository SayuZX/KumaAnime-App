import 'dart:async';

import 'package:better_player/better_player.dart';
import 'package:better_player/src/video_player/video_player.dart' show VideoPlayerController;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a pending seek cannot undo pause; only explicit replay starts a completed video', (tester) async {
    const channel = MethodChannel('better_player_channel');
    const events = MethodChannel('better_player_channel/videoEvents1');
    final messenger = tester.binding.defaultBinaryMessenger;
    final commands = <String>[];
    Completer<void>? blockSeek;
    messenger.setMockMethodCallHandler(events, (_) async => null);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') return {'textureId': 1};
      if (call.method == 'play' || call.method == 'pause') commands.add(call.method);
      if (call.method == 'seekTo') {
        commands.add('seek:${call.arguments['location']}');
        await blockSeek?.future;
      }
      return null;
    });
    final backend = BetterPlayerWrapper();
    final video = VideoPlayerController();
    backend.controller.videoPlayerController = video;
    await tester.pump();
    const end = Duration(minutes: 1);
    video.value = VideoPlayerValue(duration: end, position: end);
    await backend.seekTo(Duration.zero);
    expect(commands, ['seek:0']);
    expect(backend.isPlaying, isFalse);

    video.value = VideoPlayerValue(duration: end, position: end);
    await backend.play();
    expect(commands, ['seek:0', 'seek:0', 'play']);
    expect(backend.isPlaying, isTrue);

    blockSeek = Completer<void>();
    final seeking = backend.seekTo(const Duration(seconds: 15));
    await tester.pump();
    await backend.pause();
    blockSeek.complete();
    await seeking;
    expect(commands.last, 'pause');
    expect(backend.isPlaying, isFalse);
    expect(backend.position, 15000);

    commands.clear();
    blockSeek = Completer<void>();
    video.value = VideoPlayerValue(duration: end, position: end);
    final replay = backend.play();
    await tester.pump();
    await backend.pause();
    blockSeek.complete();
    await replay;
    expect(commands, ['seek:0', 'pause']);
    expect(backend.isPlaying, isFalse);
    backend.dispose();
    await tester.pump();
  });
}
