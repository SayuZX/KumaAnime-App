part of 'nchat_media_device.dart';

Future<void> _playbackUntil(String label, bool Function() ready) async {
  final clock = Stopwatch()..start();
  while (!ready()) {
    if (_errors > 0 || clock.elapsed > const Duration(seconds: 35)) {
      throw StateError('Playback: $label');
    }
    await _driver.pump(const Duration(milliseconds: 100));
  }
}

Future<_Data> _playbackCoverage(_Data cmd) async {
  final room = cmd['room'] as String;
  final entry = await _vault.entry(cmd['id']);
  if (entry == null ||
      entry.room != room ||
      entry.messageId != cmd['message']) {
    throw StateError('Playback: invalid local entry');
  }
  final local = ChatMessage.fromMap(entry.metadata, entry.messageId);
  final visual = local.type == MessageType.video;
  final manager = NChatDownloads.instance;
  ChatMessage message = local;
  if (cmd['legacy'] == true) {
    // The legacy cache predates publication markers and integrity stamps.
    message = ChatMessage(
      id: 'legacy-${local.id}',
      senderId: local.senderId,
      type: local.type,
      mediaUrl: 'https://example.invalid/old.mp4',
      extras: local.extras,
    );
    final cache = await manager.cacheFor(_uid);
    final old = manager.task(room, message);
    await cache.prepare();
    await entry.file.copy(cache.file(old.record).path);
    await cache.register(old.record, null);
  }
  final navigator = Navigator.of(_view.currentContext!, rootNavigator: true);
  final closed = Completer<void>();
  void open() {
    final route = NChatMediaViewer.open(
      _view.currentContext!,
      room: Conversation(
        id: room,
        participants: [_uid, cmd['peer']],
        name: room,
      ),
      messages: [message],
      initial: message,
      profiles: {
        message.senderId: {'nickname': entry.sent ? 'Ayu' : 'Raka'},
      },
      tagFor: (item) => 'media:$room:${item.id}',
    );
    closed.complete(route);
  }

  await _draw(
    Scaffold(
      body: Center(
        child: NChatBubble(
          conversationId: room,
          message: message,
          mine: entry.sent,
          myUid: _uid,
          delivery: NChatDelivery.sent,
          onTapImage: open,
        ),
      ),
    ),
  );
  final task = manager.task(room, message);
  if (await task.cached == null) throw StateError('Playback: no verified copy');
  await _driver.pump(const Duration(milliseconds: 350));
  if (cmd['step'] == 'bubble') return {'ready': task.file != null};
  await _tap(find.byType(NChatBubble));
  await _visible(find.byType(NChatGalleryViewer));
  if (!visual) {
    await _playbackUntil(
      'missing decoded photo',
      () => find.byType(RawImage).evaluate().any((element) {
        final image = (element.widget as RawImage).image;
        return image != null && image.width >= 960;
      }),
    );
    navigator.pop();
    await closed.future;
    await _driver.pump(const Duration(milliseconds: 350));
    return {'photo': true};
  }
  final videos = find.byType(NChatVideoPage);
  await _playbackUntil('video never started', () {
    if (videos.evaluate().length != 1) return false;
    final session = _driver.widget<NChatVideoPage>(videos).session;
    final state = session.player.state;
    return session.ready &&
        state.playing &&
        state.position.inMilliseconds > 120 &&
        (state.width ?? 0) > 0 &&
        (state.height ?? 0) > 0 &&
        session.surface.id.value != null;
  });
  final session = _driver.widget<NChatVideoPage>(videos).session;
  final player = session.player;
  final first = player.state.position;
  final clip = await player.screenshot().timeout(const Duration(seconds: 10));
  if (clip == null || clip.isEmpty)
    throw StateError('Playback: no decoded frame');
  final resolution = [player.state.width, player.state.height];
  final seconds = player.state.duration.inMilliseconds;
  final audio = player.state.tracks.audio
      .where((track) => track.id != 'auto' && track.id != 'no')
      .isNotEmpty;
  await _playbackUntil('position stalled', () => player.state.position > first);
  if (cmd['step'] == 'exercise') {
    final loc = AppLocalizations.of(_view.currentContext!);
    if (find.byType(NChatVideoControls).evaluate().isEmpty) {
      await _driver.tap(videos);
    }
    await _tap(find.byTooltip(loc.ncmPause));
    await _playbackUntil(
      'pause did not release audio',
      () =>
          !player.state.playing &&
          AudioSessionManager.instance.activeUse != AudioUse.video,
    );
    await _tap(find.byTooltip(loc.audioMute));
    await _playbackUntil('mute', () => player.state.volume == 0);
    await _tap(find.byTooltip(loc.ncmUnmute));
    await _tap(find.byTooltip(loc.bcPlaybackSpeed));
    await _playbackUntil('speed', () => player.state.rate > 1);
    final slider = find.byType(Slider);
    final seek = _driver.getRect(slider);
    await _driver.tapAt(seek.center);
    await _playbackUntil(
      'seek',
      () => (player.state.position.inMilliseconds - seconds / 2).abs() < 1200,
    );
    await _tap(find.byTooltip(loc.ncmPlay));
    await _playbackUntil('resume', () => player.state.playing);
  }
  final released = Completer<void>();
  final subscription = player.stream.playing.listen(
    (_) {},
    onDone: released.complete,
  );
  navigator.pop();
  await closed.future;
  await released.future.timeout(const Duration(seconds: 12));
  await subscription.cancel();
  await _playbackUntil(
    'leaked surface or audio after pop',
    () =>
        videos.evaluate().isEmpty &&
        !player.state.playing &&
        AudioSessionManager.instance.activeUse != AudioUse.video,
  );
  return {
    'firstMs': first.inMilliseconds,
    'frame': base64Encode(clip),
    'resolution': resolution,
    'audio': audio,
    'durationMs': seconds,
    'offline': _network.offline,
    'released': true,
  };
}
