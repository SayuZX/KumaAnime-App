part of 'nchat_media_device.dart';

Future<void>? _fontSelection;
VideoPlayerController? _movie;

Future<_Data> _platform(_Data command) async {
  final loc = AppLocalizations.of(_view.currentContext!);
  final font = EmojiFontService.instance;
  switch (command['step']) {
    case 'releases':
      await _draw(const NChatAboutPage());
      await _tap(find.text(loc.ncWhatsNew));
      return {};
    case 'pickFont':
      await _draw(const Scaffold());
      final entry = hubCatalog(loc, null).entries['emoji']!;
      _fontSelection = openHubEntry(_view.currentContext!, entry);
      await _tap(find.text(loc.ncEmojiFontImport));
      return {};
    case 'fontResult':
      await _fontSelection!.timeout(const Duration(seconds: 12));
      final name = font.displayName.value;
      final loaded = font.active && AppTokens.emojiFallback.contains(EmojiFontService.familyName);
      await font.clear();
      return {'name': name, 'loaded': loaded, 'cleared': !font.active};
    case 'pickPhoto':
      if (await DeviceMediaService.instance.galleryAccess()) {
        throw StateError('test needs a profile without library access');
      }
      await _tap(find.byTooltip(loc.ncAttach));
      await _tap(find.text(loc.ncAttachGallery));
      await _tap(find.text(loc.cbContinue));
      return {};
    case 'review':
      await _visible(find.byTooltip(loc.ncAttachSendCount('1')));
      return {'fullAccess': await DeviceMediaService.instance.galleryAccess()};
    case 'registerAlerts':
      final current = await _sessions.register(_uid);
      final device = current.current;
      final id = command['installation'] as String;
      await SupportChatService.instance.registerDevice(deviceId: id, token: id,
          platform: 'android', locale: 'id', notificationsAllowed: true);
      await _sessions.request(_uid, 'register', {
        'model': device.model, 'os': device.os, 'version': device.version,
        'platform': device.platform, 'push': id, 'hidden': false,
      });
      await NotificationService().init(requestPermission: false);
      return {'alerts': current.alerts};
    case 'notify':
      final native = AwesomeNotifications();
      final before = await native.getAllActiveNotificationIdsOnStatusBar();
      final message = RemoteMessage(data: command['data'] as _Data);
      await PushNotificationService.handleBackgroundMessage(message);
      final timeout = DateTime.now().add(const Duration(seconds: 8));
      final expected = command['addressed'] == true;
      final newIds = <int>{};
      do {
        final ids = await native.getAllActiveNotificationIdsOnStatusBar();
        newIds.addAll(ids.where((id) => !before.contains(id)));
        if (!expected || newIds.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      } while (DateTime.now().isBefore(timeout));
      for (final id in newIds) {
        await native.cancel(id);
      }
      return {'displayed': newIds.length};
    case 'pip':
      final local = File('${_root.path}/qa-playback.mp4');
      await local.writeAsBytes(base64Decode(command['bytes']), flush: true);
      final player = _movie = VideoPlayerController.file(local);
      await player.initialize();
      await player.setLooping(true);
      await player.setVolume(0);
      await _draw(Scaffold(body: Center(child: AspectRatio(
        aspectRatio: player.value.aspectRatio, child: VideoPlayer(player),
      ))));
      await player.play();
      await _waitForPlayback(player);
      final entered = bars.pipChanges.firstWhere((active) => active);
      if (!await bars.enterPip()) throw StateError('pip unavailable');
      return {
        'pip': await entered.timeout(const Duration(seconds: 35)),
        'width': player.value.size.width,
      };
    case 'restore':
      final player = _movie!;
      await _waitForPlayback(player);
      final playing = player.value.isPlaying && player.value.position > Duration.zero;
      await _draw(const Scaffold());
      await player.dispose();
      _movie = null;
      return {'playing': playing};
    default:
      throw ArgumentError('Unknown platform action');
  }
}

Future<void> _waitForPlayback(VideoPlayerController player) async {
  final initial = player.value.position;
  final advancing = Completer<void>();
  void observe() {
    final state = player.value;
    if (!advancing.isCompleted && state.isPlaying && state.position != initial &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      advancing.complete();
    }
  }
  player.addListener(observe);
  try {
    await advancing.future.timeout(const Duration(seconds: 15));
    await WidgetsBinding.instance.endOfFrame;
  } finally {
    player.removeListener(observe);
  }
}
