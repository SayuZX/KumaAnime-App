import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/messages/callEngine.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nova_together/controllers/together_session.dart';
import 'package:kumaanime/features/nova_together/services/audio_session_service.dart';
import 'package:kumaanime/features/nova_together/services/connection_service.dart';
import 'package:kumaanime/features/nova_together/services/rtc_service.dart';
import 'package:kumaanime/features/nova_together/services/screen_share_service.dart';
import 'package:permission_handler/permission_handler.dart';

import 'room_downlink.dart';
import 'room_repository.dart';

final class RoomCall extends ChangeNotifier {
  RoomCall(
    RoomRepository repository,
    RoomInfo room, {
    required bool mic,
    required bool camera,
  }) : signal = RoomSignal(repository, room),
       _mic = mic,
       _cameraOff = !room.video || !camera;

  final RoomSignal signal;
  late final together = TogetherSession(signal)..addListener(_changed);
  final _connection = ConnectionService();
  final _sound = RoomAudioSession();
  AudioLease? get audioLease => _audio;
  bool _resumeMic = false;
  bool _speaking = false;
  bool get speaking => _mic && _speaking;
  bool get deafened => _sound.deafened;
  bool get canSetSensitivity => _sound.canSetSensitivity;
  double get sensitivity => _sound.sensitivity;
  bool get canIsolateVoice => _sound.canIsolateVoice;
  bool get voiceIsolation => _sound.isolation;
  bool get canBlur => canMirror && _sound.canBlur;
  bool get blurred => canBlur && _sound.blurred;
  bool get canShare =>
      room.together && ScreenShareService.supported && CallNative.canShowMedia;
  bool get canShareAudio => canShare && _sound.canShareAudio;
  bool get sharePaused => _publisher?.sharePaused ?? false;
  bool get _reduced =>
      _settings.flag('reduceCallData') ||
      _settings.flag('lowBandwidth') ||
      _settings.flag('dataSaver');
  int get maxShareQuality =>
      RtcService.quality(4, room.maxQuality, saver: _reduced);
  int _shareQuality = 1;
  int get shareQuality => _shareQuality.clamp(0, maxShareQuality);
  RoomInfo get room => signal.room;
  final _settings = NChatSettings.instance;
  late final CallSessionLease lease;
  AudioLease? _audio;
  StreamSubscription<User?>? _auth;
  Timer? _tick, _watchdog, _grace;
  Future<void>? _initializing;
  Future<void>? _stopping;
  CallEngine? _publisher;
  RoomDownlink? _downlink;
  bool _ending = false, _syncing = false, _again = false;
  late final _native = NChatNativeCallService(
    lease: lease,
    controls: () => (
      muted: !mic,
      canMute: ready && !deafened && !presence.restricted && !_talking,
      nextOutput: ready ? _publisher?.alternateOutput : null,
    ),
    videoActive: () =>
        camera ||
        sharing ||
        members.any((member) => member.camera || member.sharing),
    toggleMic: toggleMic,
    selectOutput: setOutput,
    showPeer: () => previewAllowed(signal.repository.owner, room.convId),
  );
  bool _mic, _cameraOff;
  bool _started = false;
  AppLifecycleListener? _effects;
  String? _route;
  bool changingVideo = false;
  bool controlling = false;
  bool stage = false;
  bool supportsControls = false;
  int? spotlight;
  RoomPresence presence = roomPresence(const {});
  List<int>? visibleFeeds;
  bool _talking = false;
  bool _mirror = true;
  bool get canMirror => camera && (_publisher?.frontCamera ?? false);
  bool get host => presence.role == RoomRole.host;
  bool get moderator => presence.role != RoomRole.member;
  bool get talking => _talking;
  Object? error;
  CallPhase get phase => lease.phase;
  bool get ready =>
      !_ending && phase == CallPhase.ongoing && _publisher != null;
  bool get mic => _mic;
  bool get camera => room.mediaVideo && !_cameraOff && !sharing;
  bool get sharing => _publisher?.sharing ?? false;
  bool get mirror => _mirror && canMirror;
  String get output => _publisher?.route ?? 'auto';
  List<RoomMember> get members => _downlink?.participants ?? const [];
  RTCVideoRenderer? get local => _publisher?.localRenderer;
  RTCVideoRenderer? remote(int feed) => _downlink?.renderer(feed);
  CallQuality get quality {
    final up = _publisher?.stats.quality ?? CallQuality.unknown;
    final down = _downlink?.stats.quality ?? CallQuality.unknown;
    return up.index > down.index ? up : down;
  }

  bool reserve(WidgetBuilder restore) {
    final value = CallSessionManager.instance.reserveGroup(
      id: room.id,
      title: room.title,
      video: room.mediaVideo,
      restore: restore,
      leave: _finish,
    );
    if (value == null) return false;
    lease = value;
    return true;
  }

  void _changed() {
    if (_ending) return;
    _native.refresh();
    notifyListeners();
  }

  Future<void> start() async {
    if (_ending || _started) return;
    _started = true;
    if (room.together && Platform.isIOS) {
      _effects = AppLifecycleListener(
        onResume: () async {
          if (!ready) return;
          await _sound.refresh();
          _changed();
        },
      );
    }
    _auth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user?.uid != signal.repository.owner || user?.isAnonymous == true)
        unawaited(lease.leave());
    });
    try {
      if (!await NChatPermissionSheet.microphone(() => !_ending)) {
        throw const NovaMemberException('permission-denied', 'mic_permission');
      }
      if (_ending) return;
      if (camera && !await NChatPermissionSheet.video(() => !_ending)) {
        throw const NovaMemberException(
          'permission-denied',
          'camera_permission',
        );
      }
      if (_ending) return;
      if (_settings.text('audioOutput') == 'bluetooth' &&
          await CallNative.needsBluetoothPermission) {
        await Permission.bluetoothConnect.request();
      }
      if (_ending) return;
      final focus = await AudioSessionManager.instance.acquire(AudioUse.call);
      if (_ending) {
        await focus?.release(resume: signal.repository.active);
        return;
      }
      if (focus == null)
        throw const NovaMemberException('already-exists', 'room_busy');
      _audio = focus;
      await (_initializing = _begin());
      if (!_ending) await _connect();
    } catch (exception) {
      await _abort(exception);
    }
  }

  Future<void> _begin() async {
    await CallNative.utils('setCallAudioMode', {'active': true});
    if (_ending) return;
    if (!await _native.foreground(camera: camera)) {
      throw StateError('call_foreground');
    }
  }

  Future<void> _connect() async {
    if (_ending) return;
    if (!signal.repository.active) return lease.leave();
    final engine = _publisher = CallEngine();
    final receiver = _downlink = RoomDownlink(
      signal,
      _sound,
      _changed,
      () => _failed(engine),
    );
    engine.onMediaChanged = _changed;
    engine.onShareStopped = () {
      if (ready && _publisher == engine && sharing && !changingVideo)
        unawaited(share());
    };
    engine.onClosed = () => _failed(engine);
    engine.onDisconnected = () {
      if (_publisher != engine || _ending) return;
      _grace?.cancel();
      _grace = Timer(const Duration(seconds: 6), () => _failed(engine));
    };
    engine.onConnected = () {
      if (_publisher == engine) _grace?.cancel();
    };
    try {
      final servers = await signal.ice();
      if (_ending || _publisher != engine) return;
      await (_initializing = engine.init(
        video: room.mediaVideo,
        publisherOnly: true,
        preferSpeaker: room.video,
        simulcast: room.together && maxShareQuality >= 2,
        camera: !_cameraOff,
        iceServers: servers,
      ));
      if (_ending || _publisher != engine) return;
      engine.setMicMuted(!_mic);
      if (_route != null) await engine.selectOutput(_route!);
      if (room.together) await _sound.refresh();
      if (_ending || _publisher != engine) return;
      await engine.createOffer();
      await engine.waitForGathering();
      final description = await engine.localDescription();
      if (_ending || _publisher != engine) return;
      final answer = await signal.join(description!.sdp!, _reduced);
      if (_ending || _publisher != engine) {
        await releaseMedia(signal.leave);
        return;
      }
      if (signal.restricted) {
        _resumeMic = _mic = false;
        engine.setMicMuted(true);
      }
      await engine.setRemoteDescription(
        RTCSessionDescription(answer, 'answer'),
      );
      if (_ending || _publisher != engine) return;
      _watchdog = Timer(const Duration(seconds: 24), () => _failed(engine));
      _tick = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => _sync(),
      );
      await _sync();
    } catch (exception) {
      if (!_ending && _downlink == receiver) await _recover(exception);
    }
  }

  Future<void> _sync() async {
    if (_ending || _tick == null) return;
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    final engine = _publisher!;
    try {
      final latency = Stopwatch()..start();
      final update = await signal.sync(
        mic: _mic,
        camera: camera,
        sharing: sharing,
        visible: room.mediaVideo ? visibleFeeds : null,
        quality: shareQuality,
        paused: sharePaused,
        deafened: deafened,
      );
      if (_ending || engine != _publisher) return;
      if (room.together) {
        final state = update['togetherState'];
        if (state is Map<String, dynamic>) {
          together.update(state, latency.elapsed);
        } else {
          together.suspend(restricted: true);
        }
      }
      final nextSpeaking = update['speaking'] == true;
      final next = roomPresence(update);
      final nextSpotlight = update['spotlight'] as int?;
      final nextStage = update['stage'] == true;
      final supported = update.containsKey('role');
      if (presence != next ||
          _speaking != nextSpeaking ||
          spotlight != nextSpotlight ||
          stage != nextStage ||
          supportsControls != supported) {
        presence = next;
        _speaking = nextSpeaking;
        spotlight = nextSpotlight;
        stage = nextStage;
        supportsControls = supported;
        if (presence.restricted) {
          _resumeMic = _talking = _mic = false;
          engine.setMicMuted(true);
        }
        _changed();
      }
      if (update['active'] == true && engine.connected && !ready) {
        _watchdog?.cancel();
        _connection.connected();
        lease.connected();
        engine.monitor(signal.repository.owner);
        _changed();
      }
      await _downlink!.apply(update);
    } catch (exception) {
      if (!_ending && _publisher == engine) unawaited(_recover(exception));
    } finally {
      _syncing = false;
      if (_again) {
        _again = false;
        unawaited(_sync());
      }
    }
  }

  void _failed(CallEngine engine) {
    if (!_ending && _publisher == engine)
      unawaited(_recover(TimeoutException('room_transport')));
  }

  Future<void> _recover(Object exception) async {
    if (_ending || _publisher == null) return;
    final delay = _connection.retry(exception);
    if (delay == null || !signal.repository.active) return _abort(exception);
    lease.reconnecting();
    if (room.together) together.suspend();
    final wasSharing = sharing;
    final stopped = _stopping = _stopMedia(reconnecting: true);
    _changed();
    await stopped;
    if (wasSharing && !_ending) await _native.foreground(camera: camera);
    await Future<void>.delayed(delay);
    if (!_ending) await _connect();
  }

  void toggleMic() {
    if (!ready || deafened || presence.restricted || _talking) return;
    _setMic(!_mic);
  }

  void pushToTalk(bool pressed) {
    if (_talking == pressed ||
        pressed && (!ready || deafened || _mic || presence.restricted))
      return;
    _talking = pressed;
    _setMic(pressed);
  }

  void _setMic(bool enabled) {
    _mic = enabled;
    _publisher?.setMicMuted(!enabled);
    _changed();
    unawaited(_sync());
  }

  void toggleDeafen() {
    if (!ready) return;
    if (!deafened) {
      _resumeMic = _mic && !_talking;
      _talking = false;
    }
    _sound.deafened = !deafened;
    unawaited(_downlink!.refreshAudio());
    _setMic(!deafened && _resumeMic && !presence.restricted);
  }

  double volume(int feed) => _downlink?.volume(feed) ?? 1;

  Future<void> setVolume(int feed, double gain) async {
    if (!ready) return;
    await _downlink!.setVolume(feed, gain);
    _changed();
  }

  Future<void> setSensitivity(double value) async {
    if (ready && await _sound.setSensitivity(value)) _changed();
  }

  Future<bool> toggleVoiceIsolation() async {
    if (!ready || !await _sound.toggleIsolation()) return false;
    _changed();
    return true;
  }

  Future<bool> toggleBlur() async {
    if (!ready || !canBlur) return false;
    return _sound.openPortrait();
  }

  void toggleMirror() {
    if (!ready || !canMirror) return;
    _mirror = !_mirror;
    _changed();
  }

  Future<bool> control(
    RoomCommand action, {
    bool? enable,
    int? target,
    RoomReaction? reaction,
  }) async {
    if (!ready || !supportsControls || controlling) return false;
    controlling = true;
    _changed();
    try {
      await signal.control(
        action,
        enable: enable,
        target: target,
        reaction: reaction,
      );
      await _sync();
      return true;
    } on NovaMemberException catch (error) {
      Logs.messages.log('Call control: ${error.code}');
      return false;
    } finally {
      controlling = false;
      _changed();
    }
  }

  Future<bool> toggleCamera() => _changeVideo((engine) async {
    if (sharing) return;
    if (_cameraOff) {
      if (!await NChatPermissionSheet.video(() => !_ending) ||
          _publisher != engine ||
          _ending) {
        throw StateError('camera_permission');
      }
      if (!await _native.foreground(camera: true) ||
          _publisher != engine ||
          _ending) {
        throw StateError('camera_foreground');
      }
    }
    try {
      await engine.setCameraOff(!_cameraOff);
    } finally {
      if (_publisher == engine && !_ending) {
        _cameraOff = engine.cameraOff;
        if (_cameraOff && Platform.isAndroid)
          await _native.foreground(camera: false);
        unawaited(_sync());
      }
    }
  });

  Future<bool> setOutput(String choice) async {
    if (!ready) return false;
    if (Platform.isAndroid &&
        choice == 'bluetooth' &&
        await CallNative.needsBluetoothPermission &&
        !(await Permission.bluetoothConnect.request()).isGranted)
      return false;
    if (!ready || !await _publisher!.selectOutput(choice)) return false;
    _route = choice;
    return true;
  }

  Future<bool> switchCamera() =>
      _changeVideo((engine) => engine.switchCamera());

  Future<bool> share({int quality = 1, bool internalAudio = false}) =>
      _changeVideo((engine) async {
        final enable = !engine.sharing;
        if (enable) {
          if (!canShare ||
              internalAudio && !canShareAudio ||
              !await engine.requestShare() ||
              _publisher != engine ||
              !ready ||
              !canShare) {
            throw StateError('projection_blocked');
          }
          _shareQuality = quality.clamp(0, maxShareQuality);
          if (!await _native.foreground(camera: camera, projection: true)) {
            throw StateError('projection');
          }
        }
        try {
          if (_publisher == engine && !_ending) {
            await engine.setSharing(
              enable,
              quality: shareQuality,
              internalAudio: internalAudio,
            );
          }
        } finally {
          if (!_ending && _publisher == engine && !sharing) {
            _cameraOff = engine.cameraOff;
            await _native.foreground(camera: camera);
          }
          if (_publisher == engine) unawaited(_sync());
        }
      });

  Future<bool> pauseShare() => _changeVideo((engine) async {
    if (!sharing) throw StateError('projection_inactive');
    await engine.pauseShare();
    if (_publisher == engine) unawaited(_sync());
  });

  Future<bool> _changeVideo(Future<void> Function(CallEngine) action) async {
    if (!ready || !room.mediaVideo || changingVideo) return false;
    changingVideo = true;
    _changed();
    try {
      final engine = _publisher!;
      await action(engine);
      if (Platform.isIOS && room.together && camera && ready)
        await _sound.refresh();
      return ready && _publisher == engine;
    } catch (exception) {
      Logs.messages.log('Group video: ${exception.runtimeType}');
      return false;
    } finally {
      changingVideo = false;
      _changed();
      if (ready && sharing && _publisher!.projectionRevoked) unawaited(share());
    }
  }

  Future<void> _abort(Object exception) async {
    if (_ending) return;
    error = exception;
    Logs.messages.log('Group call stopped: ${exception.runtimeType}');
    await lease.leave();
  }

  Future<void> _stopMedia({bool reconnecting = false}) async {
    _tick?.cancel();
    _tick = null;
    if (_talking) _talking = _mic = false;
    _speaking = false;
    visibleFeeds = null;
    _watchdog?.cancel();
    _grace?.cancel();
    final engine = _publisher;
    final receiver = _downlink;
    _publisher = null;
    _downlink = null;
    if (!reconnecting) unawaited(releaseMedia(signal.leave));
    await Future.wait([
      if (engine != null) releaseMedia(engine.dispose),
      if (receiver != null) releaseMedia(receiver.dispose),
    ]);
  }

  Future<void> _finish() async {
    _ending = true;
    _effects?.dispose();
    if (room.together) together.suspend();
    lease.ending();
    notifyListeners();
    try {
      final auth = _auth;
      _auth = null;
      if (auth != null) unawaited(releaseMedia(auth.cancel));
      final init = _initializing;
      if (init != null) await releaseMedia(() => init);
      await _stopping;
      await _stopMedia();
      await releaseMedia(_sound.dispose);
    } finally {
      try {
        await _native.stop(
          error == null ? CallEndReason.ended : CallEndReason.failed,
        );
        if (_audio != null) {
          await CallNative.utils('setCallAudioMode', {'active': false});
        }
        await _audio?.release(resume: signal.repository.active);
      } finally {
        lease.release();
        notifyListeners();
        if (room.together) together.dispose();
        dispose();
      }
    }
  }
}
