import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:kumaanime/features/nova_together/services/rtc_service.dart';
import 'package:kumaanime/features/nova_together/services/screen_share_service.dart';

class CallConfig {
  CallConfig._();

  static Future<List<Map<String, dynamic>>> iceServers() async {
    try {
      final config = FirebaseRemoteConfig.instance;
      try {
        await config.fetchAndActivate().timeout(const Duration(seconds: 3));
      } catch (_) {}
      final raw = config.getString('webrtc_ice_servers').trim();
      if (raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final servers = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .where((e) => e['urls'] != null)
              .toList();
          if (servers.isNotEmpty) return servers;
        }
      }
    } catch (err) {
      Logs.messages.log('ICE configuration: ${err.runtimeType}');
    }
    final turnUrls = RuntimeKeys.turnUrls.trim();
    if (turnUrls.isNotEmpty) {
      return [
        {
          'urls': ['stun:stun.l.google.com:19302'],
        },
        {
          'urls': turnUrls
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
          'username': RuntimeKeys.turnUsername,
          'credential': RuntimeKeys.turnCredential,
        },
      ];
    }
    return [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
          'stun:stun2.l.google.com:19302',
          'stun:stun3.l.google.com:19302',
          'stun:stun4.l.google.com:19302',
        ],
      },
    ];
  }
}

class CallEngine {
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  final stats = CallStats();
  final _settings = NChatSettings.instance;
  RTCPeerConnection? _pc;
  MediaStream? _local;
  MediaStream? _cameraStream;
  MediaStream? _display;
  final _projection = ScreenShareService();
  bool _paused = false;
  int _shareQuality = 1;
  bool _preferSpeaker = false;
  bool _publisherOnly = false;
  bool get sharePaused => _paused;
  bool get projectionRevoked => _projection.revoked;
  Future<bool> requestShare() => _projection.request();
  RTCRtpSender? _videoSender;
  bool _disposed = false;
  bool _video = false;
  bool _cameraOff = false;
  bool _front = true;
  String _route = 'auto';
  String? _alternate;
  String? get alternateOutput => _alternate;
  String _preferred = 'auto';
  Timer? _sampleTimer;
  bool _measuring = false;
  int _routeRevision = 0;
  CallQuality _videoQuality = CallQuality.unknown;
  Function(dynamic)? _previousDevices;
  late final Function(dynamic) _handleDevices = (dynamic event) {
    _previousDevices?.call(event);
    if (!_disposed) unawaited(selectOutput(_preferred));
  };

  void Function(RTCIceCandidate)? onIceCandidate;
  VoidCallback? onConnected;
  VoidCallback? onDisconnected;
  VoidCallback? onClosed;
  VoidCallback? onRemoteVideo;
  VoidCallback? onShareStopped;
  VoidCallback? onMediaChanged;

  bool get sharing => _display != null;
  bool get frontCamera => _front;
  bool get cameraOff => _cameraOff;
  String get route => _route;
  bool get connected =>
      _pc?.connectionState ==
      RTCPeerConnectionState.RTCPeerConnectionStateConnected;
  bool get _economy =>
      _settings.flag('reduceCallData') ||
      _settings.flag('lowBandwidth') ||
      _settings.flag('dataSaver');

  Future<void> init({
    required bool video,
    bool publisherOnly = false,
    bool camera = true,
    bool? preferSpeaker,
    bool simulcast = false,
    List<Map<String, dynamic>>? iceServers,
  }) async {
    _video = video;
    _publisherOnly = publisherOnly;
    _preferSpeaker = preferSpeaker ?? video;
    _cameraOff = video && !camera;
    _front = _settings.text('cameraFacing') != 'environment';
    final servers = iceServers ?? await CallConfig.iceServers();
    if (_disposed) return;
    if (video) {
      await localRenderer.initialize();
      if (!publisherOnly) await remoteRenderer.initialize();
    }
    final pc = _pc = await createPeerConnection({
      'iceServers': servers,
      'sdpSemantics': 'unified-plan',
      'continualGatheringPolicy': publisherOnly
          ? 'gather_once'
          : 'gather_continually',
    });
    pc.onIceCandidate = (candidate) => onIceCandidate?.call(candidate);
    pc.onTrack = (event) {
      if (_disposed ||
          publisherOnly ||
          !video ||
          event.streams.isEmpty ||
          event.track.kind != 'video')
        return;
      remoteRenderer.srcObject = event.streams.first;
      onRemoteVideo?.call();
    };
    pc.onConnectionState = (state) {
      if (_disposed) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          onConnected?.call();
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          onDisconnected?.call();
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
          onClosed?.call();
        default:
          break;
      }
    };
    final echo = _settings.flag('echoCancellation');
    final suppression = _settings.flag('noiseSuppression');
    final gain = _settings.flag('autoGain');
    final stream = _local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': echo,
        'noiseSuppression': suppression,
        'autoGainControl': gain,
        'optional': [
          {'googEchoCancellation': echo},
          {'googEchoCancellation2': echo},
          {'googNoiseSuppression': suppression},
          {'googAutoGainControl': gain},
        ],
      },
      if (video && camera) 'video': _cameraOptions(),
    });
    if (stream.getAudioTracks().isEmpty ||
        (video && camera && stream.getVideoTracks().isEmpty)) {
      throw StateError('Missing required call tracks');
    }
    if (video && camera) {
      _cameraStream = stream;
      await localRenderer.setSrcObject(stream: stream);
    }
    for (final track in stream.getTracks()) {
      if (track.kind != 'video') {
        await pc.addTrack(track, stream);
        continue;
      }
      if (publisherOnly &&
          simulcast &&
          !_economy &&
          _settings.number('cameraQuality') != 1) {
        try {
          final caps = await getRtpSenderCapabilities('video');
          if (caps.codecs?.any(
                (codec) => codec.mimeType.toLowerCase() == 'video/vp8',
              ) ==
              true) {
            final transceiver = await pc.addTransceiver(
              track: track,
              init: RTCRtpTransceiverInit(
                direction: TransceiverDirection.SendOnly,
                streams: [stream],
                sendEncodings: RtcService.simulcast(),
              ),
            );
            _videoSender = transceiver.sender;
          }
        } on PlatformException catch (error) {
          Logs.messages.log('RTC capabilities: ${error.code}');
        } on String catch (error) {
          // The native adapter reports unsupported transceivers as strings.
          if (!error.startsWith('Unable to RTCPeerConnection::addTransceiver:'))
            rethrow;
          Logs.messages.log('RTC using single camera encoding');
        }
      }
      _videoSender ??= await pc.addTrack(track, stream);
    }
    if (_cameraOff && publisherOnly) {
      final transceiver = await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendOnly,
          streams: [stream],
        ),
      );
      _videoSender = transceiver.sender;
    }
    _previousDevices = navigator.mediaDevices.ondevicechange;
    navigator.mediaDevices.ondevicechange = _handleDevices;
    await selectOutput(_settings.text('audioOutput'));
  }

  Future<void> _capBandwidth() async {
    final economy = _economy;
    if (!economy && !_video) return;
    final senders = await _pc!.getSenders();
    if (_disposed) return;
    for (final sender in senders) {
      final video = sender.senderId == _videoSender?.senderId;
      if (!video && !economy && !sharing) continue;
      final screen = video && sharing
          ? RtcService.adaptive(_shareQuality, stats.quality)
          : null;
      final params = sender.parameters;
      final encodings = params.encodings;
      if (encodings == null || encodings.isEmpty) continue;
      if (video) {
        params.degradationPreference = screen == null
            ? RTCDegradationPreference.BALANCED
            : RTCDegradationPreference.MAINTAIN_RESOLUTION;
      }
      for (final encoding in encodings) {
        if (!video) {
          encoding.priority = RTCPriorityType.high;
          encoding.maxBitrate = economy ? 24000 : 64000;
        } else {
          final bitrate =
              screen?.bitrate ??
              switch (stats.quality) {
                CallQuality.poor => 240000,
                CallQuality.fair => economy ? 360000 : 650000,
                _ => economy ? 420000 : 1800000,
              };
          final scale = screen != null
              ? RtcService.profiles[_shareQuality].height / screen.height
              : !economy && stats.quality == CallQuality.poor
              ? 2.0
              : 1.0;
          RtcService.adaptEncoding(
            encoding,
            layered: encodings.length == 3,
            bitrate: bitrate,
            scale: scale,
            fps: screen?.fps ?? (economy ? 15 : 30),
          );
        }
      }
      if (await sender.setParameters(params) && video)
        _videoQuality = stats.quality;
    }
  }

  Future<RTCSessionDescription?> localDescription() =>
      _pc!.getLocalDescription();

  Future<void> waitForGathering() async {
    final pc = _pc!;
    const complete = RTCIceGatheringState.RTCIceGatheringStateComplete;
    final gathered = Completer<void>();
    pc.onIceGatheringState = (state) {
      if (state == complete && !gathered.isCompleted) gathered.complete();
    };
    try {
      if (await pc.getIceGatheringState() != complete) {
        await gathered.future.timeout(const Duration(seconds: 10));
      }
    } finally {
      pc.onIceGatheringState = null;
    }
  }

  Future<RTCSessionDescription> createOffer({bool restart = false}) async {
    final pc = _pc!;
    if (restart) await pc.restartIce();
    final offer = await pc.createOffer({if (restart) 'iceRestart': true});
    await pc.setLocalDescription(offer);
    return offer;
  }

  Future<RTCSessionDescription> createAnswer() async {
    final pc = _pc!;
    if (_cameraOff && _videoSender == null) {
      // Use the offered m-line, not a second transceiver. No local capture is
      // needed until the user explicitly enables the camera or shares a screen.
      final video = (await pc.getTransceivers()).firstWhere(
        (item) => item.receiver.track?.kind == 'video',
      );
      await video.setDirection(TransceiverDirection.SendRecv);
      await video.sender.setStreams([_local!]);
      _videoSender = video.sender;
    }
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    return answer;
  }

  Future<void> setRemoteDescription(RTCSessionDescription description) =>
      _pc!.setRemoteDescription(description);

  Future<void> addRemoteCandidate(RTCIceCandidate candidate) async {
    if (_disposed) return;
    try {
      await _pc!.addCandidate(candidate);
    } catch (error) {
      Logs.messages.log('ICE candidate rejected: ${error.runtimeType}');
    }
  }

  static const _apple = MethodChannel('app.kumaanime/voice-note');

  Future<List<String>> outputs() async {
    if (Platform.isIOS)
      return await _apple.invokeListMethod<String>('outputs') ?? const [];
    return (await Helper.audiooutputs).map((d) => d.deviceId).toSet().toList();
  }

  Future<bool> selectOutput(String preference) async {
    if (_disposed) return false;
    final revision = ++_routeRevision;
    _preferred = preference;
    try {
      final available = await outputs();
      if (_disposed || revision != _routeRevision) return false;
      final route =
          [
            preference,
            'wired-headset',
            'bluetooth',
            if (_preferSpeaker) 'speaker',
            'earpiece',
            'speaker',
          ].firstWhere(
            available.contains,
            orElse: () => _preferSpeaker ? 'speaker' : 'earpiece',
          );
      if (Platform.isIOS) {
        if (await _apple.invokeMethod<bool>('routeCall', route) != true)
          return false;
      } else if (available.contains(route)) {
        await Helper.selectAudioOutput(route);
      } else {
        await Helper.setSpeakerphoneOn(route == 'speaker');
      }
      if (_disposed || revision != _routeRevision) return false;
      _route = route;
      _alternate = route == 'speaker'
          ? const [
              'wired-headset',
              'bluetooth',
              'earpiece',
            ].where(available.contains).firstOrNull
          : available.contains('speaker')
          ? 'speaker'
          : null;
      onMediaChanged?.call();
      return preference == 'auto' || preference == route;
    } catch (error) {
      Logs.messages.log('Call audio route: ${error.runtimeType}');
      return false;
    }
  }

  void setMicMuted(bool muted) {
    for (final track
        in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
  }

  Map<String, dynamic> _cameraOptions() {
    final height = _economy
        ? 360
        : switch (_settings.number('cameraQuality')) {
            1 => 360,
            3 => 1080,
            _ => 720,
          };
    return {
      'facingMode': _front ? 'user' : 'environment',
      'width': height * 16 ~/ 9,
      'height': height,
      'frameRate': _economy ? 15 : 30,
    };
  }

  Future<void> _releaseCamera() async {
    final stream = _cameraStream;
    if (stream == null) return;
    _cameraStream = null;
    if (stream != _local) {
      await _releaseStream(stream);
      return;
    }
    final camera = stream.getVideoTracks().first;
    camera.enabled = false;
    await _safely(() => stream.removeTrack(camera));
    await _safely(camera.stop);
  }

  Future<void> _resumeCamera() async {
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': false,
      'video': _cameraOptions(),
    });
    try {
      if (_disposed) return;
      await _videoSender!.replaceTrack(stream.getVideoTracks().first);
      if (_disposed) return;
      _cameraStream = stream;
      _cameraOff = false;
      await localRenderer.setSrcObject(stream: stream);
    } finally {
      if (_cameraStream != stream) await _releaseStream(stream);
    }
  }

  Future<void> setCameraOff(bool off) async {
    if (_disposed || !_video || sharing || off == _cameraOff) return;
    if (!off) return _resumeCamera();
    await _videoSender!.replaceTrack(null);
    if (_disposed) return;
    _cameraOff = true;
    await _releaseCamera();
    if (!_disposed) await localRenderer.setSrcObject(stream: null);
  }

  Future<void> switchCamera() async {
    if (_disposed || !_video || sharing || _cameraOff) return;
    _front = await Helper.switchCamera(_cameraStream!.getVideoTracks().first);
  }

  Future<void> pauseShare() async {
    if (_disposed || !sharing) return;
    await _projection.pause(!_paused);
    if (!_disposed && sharing) _paused = !_paused;
  }

  Future<void> setSharing(
    bool enable, {
    int quality = 1,
    bool internalAudio = false,
  }) async {
    if (_disposed || !_video || sharing == enable) return;
    if (enable) {
      _shareQuality = RtcService.quality(quality, 4, saver: _economy);
      _projection.onStopped = () => onShareStopped?.call();
      final screen = await _projection.start(_shareQuality, internalAudio);
      var transferred = false;
      try {
        if (_disposed || _projection.revoked)
          throw StateError('projection_revoked');
        final track = screen.getVideoTracks().single;
        await _videoSender!.replaceTrack(track);
        if (_disposed) return;
        _display = screen;
        transferred = true;
        await _releaseCamera();
        if (_disposed) return;
        await localRenderer.setSrcObject(stream: screen);
        await _safely(_capBandwidth);
        if (_projection.revoked) throw StateError('projection_revoked');
      } catch (_) {
        if (!_disposed && _display == screen) await setSharing(false);
        rethrow;
      } finally {
        if (!transferred) await _releaseDisplay(screen);
      }
    } else {
      final screen = _display!;
      final resume = !_cameraOff;
      _display = null;
      _paused = false;
      _cameraOff = true;
      try {
        await _videoSender!.replaceTrack(null);
      } finally {
        await _releaseDisplay(screen);
      }
      if (_disposed) return;
      await localRenderer.setSrcObject(stream: null);
      if (resume && !_disposed) await _resumeCamera();
      if (!_disposed) await _safely(_capBandwidth);
    }
  }

  Future<void> _releaseDisplay(MediaStream screen) async {
    for (final track in screen.getVideoTracks()) {
      track.onEnded = null;
      await _safely(track.stop);
    }
    await _safely(_projection.stop);
    await _safely(screen.dispose);
  }

  void monitor(String uid) {
    if (_sampleTimer != null || _disposed) return;
    unawaited(_safely(_capBandwidth));
    _sampleTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_measuring || _disposed) return;
      _measuring = true;
      try {
        final reports = await _pc!.getStats();
        if (_disposed) return;
        final previous = stats.quality;
        final speaking = stats.speaking;
        stats.sample(reports);
        if (stats.up != 0 || stats.down != 0) {
          NChatUsage.instance.transfer(
            uid,
            up: stats.up,
            down: stats.down,
            kind: _video && (!_publisherOnly || !_cameraOff || sharing)
                ? TrafficKind.video
                : TrafficKind.voice,
          );
        }
        if (_video &&
            stats.quality != _videoQuality &&
            stats.quality != CallQuality.unknown &&
            previous != stats.quality) {
          await _safely(_capBandwidth);
        }
        if (previous != stats.quality || speaking != stats.speaking)
          onMediaChanged?.call();
      } catch (error) {
        Logs.messages.log('Call statistics: ${error.runtimeType}');
      } finally {
        _measuring = false;
      }
    });
  }

  Future<void> _safely(Future<void> Function() run) async {
    try {
      await run();
    } catch (error) {
      Logs.messages.log('WebRTC operation: ${error.runtimeType}');
    }
  }

  Future<void> _releaseStream(MediaStream? stream) async {
    if (stream == null) return;
    for (final track in stream.getTracks()) {
      track.onEnded = null;
      await _safely(track.stop);
    }
    await _safely(stream.dispose);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _sampleTimer?.cancel();
    onIceCandidate = null;
    onConnected = onDisconnected = onClosed = null;
    onMediaChanged = onRemoteVideo = onShareStopped = null;
    if (_local != null &&
        identical(navigator.mediaDevices.ondevicechange, _handleDevices)) {
      navigator.mediaDevices.ondevicechange = _previousDevices;
    }
    final pc = _pc;
    if (pc != null) await _safely(pc.close);
    final display = _display;
    _display = null;
    if (display != null) await _releaseDisplay(display);
    await _safely(_projection.dispose);
    if (_cameraStream != _local) await _releaseStream(_cameraStream);
    await _releaseStream(_local);
    await _safely(localRenderer.dispose);
    await _safely(remoteRenderer.dispose);
    if (pc != null) {
      await _safely(pc.dispose);
      if (Platform.isAndroid) {
        await _safely(() => Helper.setSpeakerphoneOn(false));
      }
    }
    _pc = null;
    _display = _local = _cameraStream = null;
  }
}
