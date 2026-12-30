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
       _cameraOff = room.video && !camera;

  final RoomSignal signal;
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
      canMute: ready && !presence.restricted && !_talking,
      nextOutput: ready ? _publisher?.alternateOutput : null,
    ),
    toggleMic: toggleMic,
    selectOutput: setOutput,
    showPeer: () => previewAllowed(signal.repository.owner, room.convId),
  );
  bool _mic, _cameraOff;
  bool _started = false;
  int _attempts = 0;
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
  bool get camera => room.video && !_cameraOff && !sharing;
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
      video: room.video,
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
      _changed,
      () => _failed(engine),
    );
    engine.onMediaChanged = _changed;
    engine.onShareStopped = () {
      if (ready && sharing) unawaited(share());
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
      await (_initializing = engine.init(
        video: room.video,
        publisherOnly: true,
        camera: !_cameraOff,
      ));
      if (_ending) return;
      engine.setMicMuted(!_mic);
      if (_route != null) await engine.selectOutput(_route!);
      await engine.createOffer();
      await engine.waitForGathering();
      final description = await engine.localDescription();
      if (_ending || _publisher != engine) return;
      final answer = await signal.join(
        description!.sdp!,
        _settings.flag('reduceCallData') ||
            _settings.flag('lowBandwidth') ||
            _settings.flag('dataSaver'),
      );
      if (_ending || _publisher != engine) {
        await releaseMedia(signal.leave);
        return;
      }
      if (signal.restricted) {
        _mic = false;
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
      final update = await signal.sync(
        mic: _mic,
        camera: camera,
        sharing: sharing,
        visible: room.video ? visibleFeeds : null,
      );
      if (_ending || engine != _publisher) return;
      final next = roomPresence(update);
      final nextSpotlight = update['spotlight'] as int?;
      final nextStage = update['stage'] == true;
      final supported = update.containsKey('role');
      if (presence != next ||
          spotlight != nextSpotlight ||
          stage != nextStage ||
          supportsControls != supported) {
        presence = next;
        spotlight = nextSpotlight;
        stage = nextStage;
        supportsControls = supported;
        if (presence.restricted) {
          _talking = _mic = false;
          engine.setMicMuted(true);
        }
        _changed();
      }
      if (update['active'] == true && engine.connected && !ready) {
        _watchdog?.cancel();
        _attempts = 0;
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
    final transient =
        exception is TimeoutException ||
        exception is NovaMemberException &&
            const {
              'aborted',
              'deadline-exceeded',
              'unavailable',
            }.contains(exception.code);
    if (!transient || _attempts >= 3 || !signal.repository.active)
      return _abort(exception);
    lease.reconnecting();
    final delay = Duration(seconds: 1 << _attempts++);
    final wasSharing = sharing;
    final stopped = _stopping = _stopMedia(reconnecting: true);
    _changed();
    await stopped;
    if (wasSharing && !_ending) await _native.foreground(camera: camera);
    await Future<void>.delayed(delay);
    if (!_ending) await _connect();
  }

  void toggleMic() {
    if (!ready || presence.restricted || _talking) return;
    _setMic(!_mic);
  }

  void pushToTalk(bool pressed) {
    if (_talking == pressed ||
        pressed && (!ready || _mic || presence.restricted))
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

  Future<bool> share() => _changeVideo((engine) async {
    final enable = !engine.sharing;
    if (!Platform.isAndroid || enable && !CallNative.canShowMedia)
      throw StateError('projection_blocked');
    if (enable) {
      if (!await Helper.requestCapturePermission() || _publisher != engine)
        return;
      if (!await _native.foreground(camera: camera, projection: true)) {
        throw StateError('projection');
      }
    }
    try {
      if (_publisher == engine) await engine.setSharing(enable);
    } finally {
      if (!_ending && _publisher == engine && !sharing) {
        _cameraOff = engine.cameraOff;
        await _native.foreground(camera: camera);
      }
    }
    unawaited(_sync());
  });

  Future<bool> _changeVideo(Future<void> Function(CallEngine) action) async {
    if (!ready || !room.video || changingVideo) return false;
    changingVideo = true;
    _changed();
    try {
      await action(_publisher!);
      return ready;
    } catch (exception) {
      Logs.messages.log('Group video: ${exception.runtimeType}');
      return false;
    } finally {
      changingVideo = false;
      _changed();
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
        dispose();
      }
    }
  }
}
