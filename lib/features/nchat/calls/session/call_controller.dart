import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callEngine.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/calls/session/call_signaling.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nova_together/services/audio_session_service.dart';
import 'package:kumaanime/features/nova_together/services/rtc_service.dart';
import 'package:kumaanime/features/nova_together/services/screen_share_service.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:permission_handler/permission_handler.dart';

final class CallController extends ChangeNotifier {
  CallController({
    required NovaDocument doc,
    required this.chatId,
    required this.type,
    required this.isCaller,
    required this.peer,
    required this.selfUid,
    required this.lease,
    required this.onFinished,
  }) : _doc = doc {
    _signaling = CallSignaling(doc, isCaller, _engine, _failed);
    _engine.onConnected = _connected;
    _engine.onDisconnected = _disconnected;
    _engine.onClosed = _failed;
    _engine.onMediaChanged = _changed;
    _engine.onRemoteVideo = () {
      _remoteVideo = true;
      _changed();
    };
    _engine.onShareStopped = () {
      if (sharing && !_finished) unawaited(toggleSharing());
    };
  }

  final NovaDocument _doc;
  final String chatId;
  final CallType type;
  final bool isCaller;
  final Map<String, String> peer;
  final String selfUid;
  final CallSessionLease lease;
  final void Function(CallController controller) onFinished;
  final CallEngine _engine = CallEngine();
  late final CallSignaling _signaling;
  AudioLease? _audio;
  StreamSubscription<NovaSnapshot>? _watch;
  Timer? _ringTimer;
  Timer? _shareAccess;
  bool _shareDenied = false;
  int _shareQuality = 1;
  bool get shareDenied => _shareDenied;
  bool get sharePaused => _engine.sharePaused;
  Future<void>? _initializing;
  Future<void>? _finishing;
  Future<bool>? _acquiring;
  CallDoc? _latest;
  CallEndReason? _endReason;
  bool _accepting = false;
  bool _answered = false;
  bool _published = false;
  bool _nativeIncoming = false;
  bool _ringtonePlaying = false;
  bool get ringtonePlaying => _ringtonePlaying;
  bool get nativeIncoming => _nativeIncoming;
  late final _native = NChatNativeCallService(
    lease: lease,
    controls: () => (
      muted: micMuted,
      canMute: ready,
      nextOutput: ready ? _engine.alternateOutput : null,
    ),
    toggleMic: toggleMic,
    selectOutput: selectOutput,
    showPeer: () => previewAllowed(selfUid, chatId),
    avatar: peer['avatar'],
    answer: isCaller ? null : _answerFromSystem,
  );
  bool _ready = false;
  bool _micMuted = false;
  bool _remoteVideo = false;
  bool _remoteCamera = true;
  bool _remoteMuted = false;
  bool _remoteSharing = false;
  bool _changingVideo = false;
  bool _deniedCamera = false;
  bool _silenced = false;
  bool _mirror = true;

  String get callId => _doc.id;
  CallPhase get phase => lease.phase;
  CallEndReason? get endReason => _endReason;
  Duration get elapsed => lease.elapsed;
  bool get video => type == CallType.video;
  bool get micMuted => _micMuted;
  bool get remoteMuted => _remoteMuted;
  bool get ready => _ready && !_finished;
  bool get sharing => _engine.sharing;
  bool get remoteSharing => _remoteSharing;
  bool get changingVideo => _changingVideo;
  bool get accepting => _accepting;
  bool get deniedCamera => _deniedCamera;
  bool get silenced => _silenced;
  bool get mirror => _mirror;

  void toggleMirror() {
    if (!ready || cameraOff || !frontCamera || sharing) return;
    _mirror = !_mirror;
    _changed();
  }

  bool get cameraOff => _engine.cameraOff;
  bool get frontCamera => _engine.frontCamera;
  String get route => _engine.route;
  bool get remoteVideoOn => _remoteVideo && (_remoteCamera || _remoteSharing);
  RTCVideoRenderer get localRenderer => _engine.localRenderer;
  RTCVideoRenderer get remoteRenderer => _engine.remoteRenderer;
  CallStats get stats => _engine.stats;
  bool get _finished => _endReason != null;
  bool get _owner => SocialService.instance.memberUid == selfUid;
  bool get _valid => !_finished && _owner && lease.current;

  void _changed() {
    if (_finished) return;
    _native.refresh();
    notifyListeners();
  }

  Future<bool> _answerFromSystem() async {
    final camera =
        video &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        await Permission.camera.isGranted;
    return accept(camera: camera);
  }

  Future<bool> _permissions({bool camera = true}) async {
    _deniedCamera = false;
    if (!await NChatPermissionSheet.microphone(() => _valid) || !_valid)
      return false;
    if (video && camera) {
      _deniedCamera = !await NChatPermissionSheet.video(() => _valid);
      if (_deniedCamera || !_valid) return false;
    }
    if (NChatSettings.instance.text('audioOutput') == 'bluetooth' &&
        await CallNative.needsBluetoothPermission) {
      await Permission.bluetoothConnect.request();
    }
    return _valid;
  }

  Future<bool> _focus() async {
    final lease = await AudioSessionManager.instance.acquire(AudioUse.call);
    if (!_valid) {
      await lease?.release(resume: _owner);
      return false;
    }
    _audio = lease;
    return lease != null;
  }

  Future<void> _init({bool camera = true}) async {
    await CallNative.utils('setCallAudioMode', {'active': true});
    if (!_valid) return;
    final started = await _native.foreground(camera: video && camera);
    if (!_valid) return;
    if (!started) throw StateError('Foreground call unavailable');
    await _engine.init(video: video, camera: camera);
    _ready = !isCaller;
    _changed();
  }

  Future<CallStartResult> dial(VoidCallback present) async {
    try {
      if (!await _permissions()) {
        await _finish(CallEndReason.failed);
        return CallStartResult.permissionDenied;
      }
      if (!await (_acquiring = _focus())) {
        await _finish(CallEndReason.busy);
        return CallStartResult.busy;
      }
      present();
      await (_initializing = _init());
      if (!_valid) return CallStartResult.started;
      final offer = await _engine.createOffer();
      if (!_valid) return CallStartResult.started;
      await _doc.set({
        'callerId': selfUid,
        'calleeId': peer['uid'],
        'participants': [selfUid, peer['uid']],
        'chatId': chatId,
        'type': type.name,
        'status': 'ringing',
        'offer': {'sdp': offer.sdp, 'type': offer.type},
        'createdAt': NovaField.serverTimestamp(),
      });
      _published = true;
      if (!_valid) {
        if (_owner) await _finalizeDocument(true);
        return CallStartResult.started;
      }
      _ready = true;
      lease.ringing();
      _signaling.start();
      _watchDoc();
      _changed();
      _arm(const Duration(seconds: 45));
      return CallStartResult.started;
    } on FirebaseException catch (error) {
      if (_finished) return CallStartResult.started;
      await _finish(
        error.code == 'already-exists'
            ? CallEndReason.busy
            : CallEndReason.failed,
      );
      return switch (error.code) {
        'permission-denied' => CallStartResult.blocked,
        'already-exists' => CallStartResult.busy,
        'unavailable' || 'deadline-exceeded' => CallStartResult.offline,
        _ => CallStartResult.failed,
      };
    } catch (error) {
      if (_finished) return CallStartResult.started;
      Logs.messages.log('Call dial: ${error.runtimeType}');
      await _finish(CallEndReason.failed, signal: _published);
      return CallStartResult.failed;
    }
  }

  Future<bool> ring(CallDoc call) async {
    _published = true;
    _latest = call;
    _watchDoc();
    final age = DateTime.now().difference(call.createdAt ?? DateTime.now());
    _arm(const Duration(seconds: 45) - (age.isNegative ? Duration.zero : age));
    if (!await (_acquiring = _focus())) {
      await _finish(CallEndReason.busy, signal: true);
      return false;
    }
    if (!_valid || phase != CallPhase.ringing) return false;
    if (_silenced) return true;
    final settings = NChatSettings.instance;
    if (Platform.isIOS &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        settings.flag('sound', room: chatId) &&
        settings.flag('inAppSounds') &&
        settings.flag('vibration', room: chatId) &&
        await Permission.microphone.isGranted &&
        _valid &&
        !_silenced) {
      _nativeIncoming = await _native.reportIncoming();
      return _valid;
    }
    if (Platform.isAndroid &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return _valid;
    }
    _ringtonePlaying = Platform.isAndroid;
    await CallNative.utils('startCallRingtone', {
      'sound':
          settings.flag('sound', room: chatId) && settings.flag('inAppSounds'),
      'vibration': settings.flag('vibration', room: chatId),
      'tone': settings.text('notificationTone', room: chatId),
      'pattern': settings.text('vibrationPattern', room: chatId),
    });
    return _valid;
  }

  void _arm(Duration time) {
    _ringTimer = Timer(time, () {
      if (phase == CallPhase.ringing) {
        unawaited(_finish(CallEndReason.missed, signal: true));
      }
    });
  }

  Future<void> silence() async {
    if (isCaller || phase != CallPhase.ringing || _silenced) return;
    _silenced = true;
    _changed();
    await Future.wait([
      CallNative.utils('stopCallSounds'),
      if (!_accepting && _nativeIncoming) _native.silence(),
      _cancelNotification(),
    ]);
  }

  Future<void> _cancelNotification() async {
    try {
      await NotificationService().cancelIncomingCall(callId);
    } on Exception catch (error) {
      Logs.messages.log('Call notification cleanup: ${error.runtimeType}');
    }
  }

  Future<void> dismissIncoming() async {
    if (!isCaller && !_answered && !_accepting && phase == CallPhase.ringing) {
      await _finish(CallEndReason.ended);
    }
  }

  Future<void> resume() async {
    if (!_valid || !_published) return;
    try {
      final latest = await _doc.get(serverOnly: true);
      if (!_valid) return;
      _onSnapshot(latest);
      if (!_valid) return;
      if (phase == CallPhase.ringing && !_accepting) {
        final created = _latest?.createdAt;
        if (created != null &&
            DateTime.now().difference(created) >= const Duration(seconds: 45)) {
          await _finish(CallEndReason.missed, signal: true);
        }
      }
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') {
        await _finish(CallEndReason.failed);
      } else {
        Logs.messages.log('Call resume: ${error.code}');
      }
    }
  }

  Future<void> reconcileIncoming() async {
    if (_finished || isCaller || _answered) return;
    _onSnapshot(await _doc.get(serverOnly: true));
  }

  void _watchDoc() {
    _watch = _doc
        .snapshots(serverOnly: true)
        .listen(
          _onSnapshot,
          onError: (Object error) {
            if (error is FirebaseException &&
                error.code == 'permission-denied') {
              unawaited(_finish(CallEndReason.failed));
            }
          },
          onDone: () {
            if (!_finished)
              unawaited(_finish(CallEndReason.failed, signal: true));
          },
        );
  }

  void _onSnapshot(NovaSnapshot snapshot) {
    if (_finished) return;
    final data = snapshot.data();
    if (data == null) {
      unawaited(_finish(CallEndReason.ended));
      return;
    }
    final call = CallDoc.fromMap(data, callId);
    if (call.status == CallStatus.ringing &&
        (_answered || _latest?.status == CallStatus.ongoing))
      return;
    _latest = call;
    if (call.isTerminal) {
      unawaited(
        _finish(switch (call.status) {
          CallStatus.busy => CallEndReason.busy,
          CallStatus.declined => CallEndReason.declined,
          CallStatus.cancelled => CallEndReason.cancelled,
          CallStatus.missed => CallEndReason.missed,
          _ => CallEndReason.ended,
        }),
      );
      return;
    }
    if (isCaller &&
        phase == CallPhase.ringing &&
        call.status == CallStatus.ringing &&
        call.calleeSeen != null &&
        !lease.delivered) {
      lease.acknowledgeRing();
      unawaited(CallNative.utils('startCallRingback'));
      _changed();
    }
    final remote = isCaller ? 'callee' : 'caller';
    final camera = data['${remote}CameraOn'] != false;
    final muted = data['${remote}Muted'] == true;
    final sharing = data['${remote}Sharing'] == true;
    if (_remoteCamera != camera ||
        _remoteMuted != muted ||
        _remoteSharing != sharing) {
      _remoteCamera = camera;
      _remoteMuted = muted;
      _remoteSharing = sharing;
      _changed();
    }
    if (call.status != CallStatus.ongoing) return;
    if (!isCaller && !_answered) {
      if (!_accepting) unawaited(_finish(CallEndReason.ended));
      return;
    }
    if (isCaller && !_answered) {
      _answered = true;
      _connecting();
    }
    _signaling.update(call);
  }

  Future<bool> accept({bool camera = true}) async {
    if (isCaller || phase != CallPhase.ringing || !_valid || _accepting)
      return false;
    _accepting = true;
    _changed();
    try {
      if (!await _permissions(camera: camera)) {
        if (_latest?.status == CallStatus.ongoing)
          await _finish(CallEndReason.ended);
        return false;
      }
      await silence();
      if (!_valid) return false;
      final data = (await _doc.get(serverOnly: true)).data();
      if (!_valid) return false;
      if (data == null || data['status'] != 'ringing') {
        await _finish(CallEndReason.ended);
        return false;
      }
      await (_initializing = _init(camera: camera));
      if (!_valid) return false;
      if (_latest?.status == CallStatus.ongoing) {
        await _finish(CallEndReason.ended);
        return false;
      }
      await _signaling.answer(CallDoc.fromMap(data, callId));
      if (!_valid) {
        if (_owner && _signaling.initialAnswerSent)
          await _writeEnd(CallEndReason.ended);
        return false;
      }
      _answered = true;
      _connecting();
      if (video && !camera) unawaited(_signaling.publish('CameraOn', false));
      if (_engine.connected) _connected();
      return true;
    } on FirebaseException catch (error) {
      await _finish(
        error.code == 'already-exists'
            ? CallEndReason.busy
            : CallEndReason.failed,
        signal: error.code != 'permission-denied',
      );
      return false;
    } catch (error) {
      Logs.messages.log('Call answer: ${error.runtimeType}');
      await _finish(CallEndReason.failed, signal: true);
      return false;
    } finally {
      _accepting = false;
      _changed();
    }
  }

  void _connecting() {
    _ringTimer?.cancel();
    unawaited(CallNative.utils('stopCallSounds'));
    unawaited(_cancelNotification());
    lease.connecting();
    _changed();
  }

  void _connected() {
    if (!_valid || !_answered) return;
    _signaling.connected();
    _engine.monitor(selfUid);
    lease.connected();
    _changed();
  }

  void _disconnected() {
    if (!_valid || !_answered) return;
    lease.reconnecting();
    _signaling.disconnected();
    _changed();
  }

  void _failed() => unawaited(_finish(CallEndReason.failed, signal: true));

  Future<void> decline() async {
    if (!isCaller && phase == CallPhase.ringing) {
      await _finish(CallEndReason.declined, signal: true);
    }
  }

  Future<void> hangUp() => _finish(
    _answered
        ? CallEndReason.ended
        : isCaller
        ? CallEndReason.cancelled
        : CallEndReason.declined,
    signal: true,
  );

  void toggleMic() {
    if (!ready) return;
    _micMuted = !_micMuted;
    _engine.setMicMuted(_micMuted);
    unawaited(_signaling.publish('Muted', _micMuted));
    _changed();
  }

  Future<List<String>> outputs() => _engine.outputs();
  Future<bool> selectOutput(String route) => _engine.selectOutput(route);

  Future<bool> toggleCamera() => _changeVideo(() async {
    if (sharing) return;
    if (cameraOff) {
      _deniedCamera = !await NChatPermissionSheet.video(() => _valid);
      if (_deniedCamera || !_valid) throw StateError('camera_permission');
      if (!await _native.foreground(camera: true) || !_valid) {
        throw StateError('camera_foreground');
      }
    }
    try {
      await _engine.setCameraOff(!cameraOff);
    } finally {
      if (_valid && cameraOff && Platform.isAndroid) {
        await _native.foreground(camera: false);
      }
    }
    if (_valid) await _signaling.publish('CameraOn', !cameraOff);
  });

  Future<bool> switchCamera() => _changeVideo(_engine.switchCamera);

  Future<bool> _changeVideo(Future<void> Function() operation) async {
    if (!ready || !video || _changingVideo) return false;
    _changingVideo = true;
    _shareDenied = _deniedCamera = false;
    _changed();
    try {
      await operation();
      return _valid;
    } catch (error) {
      Logs.messages.log('Video change: ${error.runtimeType}');
      return false;
    } finally {
      _changingVideo = false;
      _changed();
      if (_valid && sharing && _engine.projectionRevoked)
        unawaited(toggleSharing());
    }
  }

  Future<bool> pauseShare() => _changeVideo(() async {
    if (!sharing) throw StateError('projection_inactive');
    await _engine.pauseShare();
  });

  void _renewShare() {
    _shareAccess?.cancel();
    _shareAccess = Timer(const Duration(seconds: 45), () async {
      final current = _shareAccess;
      if (!_valid || !sharing) return;
      var allowed = false;
      try {
        final limit = await RoomRepository(selfUid).shareLimit();
        allowed = limit != null && limit >= _shareQuality;
      } catch (error) {
        Logs.messages.log('Share authorization: ${error.runtimeType}');
      }
      if (!_valid || !sharing || current != _shareAccess) return;
      if (allowed) {
        _renewShare();
      } else {
        try {
          await _stopSharing();
        } catch (error) {
          Logs.messages.log('Share stopped: ${error.runtimeType}');
        } finally {
          _changed();
        }
      }
    });
  }

  Future<void> _stopSharing() async {
    _shareAccess?.cancel();
    _shareAccess = null;
    try {
      await _engine.setSharing(false);
    } finally {
      if (_valid) {
        await _native.foreground(camera: !cameraOff);
        await _signaling.publish('Sharing', false);
        await _signaling.publish('CameraOn', !cameraOff);
      }
    }
  }

  Future<bool> toggleSharing({
    Future<({int quality, bool audio})?> Function(
      int limit,
      int quality,
      bool canShareAudio,
    )?
    choose,
  }) => _changeVideo(() async {
    if (sharing) return _stopSharing();
    if (!ScreenShareService.supported ||
        !_answered ||
        !CallNative.canShowMedia) {
      throw StateError('projection_blocked');
    }
    final limit = await RoomRepository(selfUid).shareLimit();
    if (limit == null) {
      _shareDenied = true;
      throw StateError('premium_required');
    }
    final settings = NChatSettings.instance;
    final maximum = RtcService.quality(
      4,
      limit,
      saver:
          settings.flag('reduceCallData') ||
          settings.flag('lowBandwidth') ||
          settings.flag('dataSaver'),
    );
    final capabilities = RoomAudioSession();
    await capabilities.refresh();
    if (!_valid || !CallNative.canShowMedia || choose == null) return;
    final options = await choose(
      maximum,
      _shareQuality.clamp(0, maximum),
      capabilities.canShareAudio,
    );
    if (options == null) return;
    _shareQuality = options.quality.clamp(0, maximum);
    if (!_valid ||
        !await _engine.requestShare() ||
        !_valid ||
        !CallNative.canShowMedia) {
      throw StateError('projection_denied');
    }
    if (!await _native.foreground(camera: !cameraOff, projection: true)) {
      throw StateError('Media projection unavailable');
    }
    try {
      if (!_valid || !CallNative.canShowMedia)
        throw StateError('projection_blocked');
      // Unlike the best-effort mute indicator, this write must be acknowledged
      // by the backend before a screen track can replace the camera.
      await _doc.update({'${_signaling.role}Sharing': true});
      if (!_valid || !CallNative.canShowMedia)
        throw StateError('projection_blocked');
      await _engine.setSharing(
        true,
        quality: _shareQuality,
        internalAudio: options.audio && capabilities.canShareAudio,
      );
      if (_valid && sharing) _renewShare();
    } on FirebaseException catch (error) {
      _shareDenied = error.code == 'permission-denied';
      rethrow;
    } finally {
      if (_valid && !sharing) await _stopSharing();
    }
  });

  Future<void> _writeEnd(CallEndReason reason) async {
    final status = switch (reason) {
      CallEndReason.failed =>
        _answered
            ? 'ended'
            : isCaller
            ? 'cancelled'
            : 'declined',
      _ => reason.name,
    };
    try {
      await _doc.update({
        'status': status,
        if (status == 'ended' || status == 'cancelled') 'endedBy': selfUid,
        if (!{'busy', 'declined'}.contains(status))
          'endedAt': NovaField.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied' || !_owner) return;
      final data = (await _doc.get(serverOnly: true)).data();
      if (data == null) return;
      _latest = CallDoc.fromMap(data, callId);
      if ((isCaller || _signaling.initialAnswerSent) &&
          data['status'] == 'ongoing' &&
          status != 'ended') {
        _answered = true;
        await _doc.update({
          'status': 'ended',
          'endedBy': selfUid,
          'endedAt': NovaField.serverTimestamp(),
        });
      }
    }
  }

  Future<void> _finish(CallEndReason reason, {bool signal = false}) {
    if (_finished) return _finishing ?? Future.value();
    _endReason = reason;
    lease.ending();
    _ringTimer?.cancel();
    _shareAccess?.cancel();
    notifyListeners();
    return _finishing = _cleanup(signal);
  }

  Future<void> _cleanup(bool signal) async {
    unawaited(CallNative.utils('stopCallSounds'));
    unawaited(_cancelNotification());
    final history = _published && _owner ? _finalizeDocument(signal) : null;
    try {
      try {
        await Future.wait<void>([
          if (_watch case final subscription?) subscription.cancel(),
          _signaling.close(),
          if (_acquiring case final focus?) focus.then<void>((_) {}),
          if (_initializing case final init?) init,
        ]);
      } catch (error) {
        Logs.messages.log('Call shutdown: ${error.runtimeType}');
      }
      await _engine.dispose();
    } finally {
      try {
        await _native.stop(_endReason);
        if (_initializing != null) {
          await CallNative.utils('setCallAudioMode', {'active': false});
        }
        await _audio?.release(resume: _owner);
      } finally {
        lease.release();
        onFinished(this);
        notifyListeners();
      }
    }
    await history;
  }

  Future<void> _finalizeDocument(bool signal) async {
    try {
      if (signal) await _writeEnd(_endReason!);
      if (!isCaller || !_owner) return;
      final call = _latest;
      final answered = _answered || call?.answeredAt != null;
      final status = answered
          ? 'answered'
          : switch (call?.isTerminal == true
                ? call!.status.name
                : _endReason!.name) {
              'busy' => 'busy',
              'declined' => 'declined',
              'missed' => 'missed',
              _ => 'cancelled',
            };
      final start = call?.answeredAt;
      final end = call?.endedAt;
      final seconds = start == null || end == null
          ? elapsed.inSeconds
          : end.difference(start).inSeconds;
      try {
        await ChatService.instance.sendCallEvent(
          chatId,
          video: video,
          status: status,
          durationSeconds: answered && seconds > 0 ? seconds : 0,
          callId: callId,
        );
      } finally {
        if (_owner) await _signaling.ice.clearHistory();
      }
    } catch (error) {
      Logs.messages.log('Call history: ${error.runtimeType}');
    }
  }
}
