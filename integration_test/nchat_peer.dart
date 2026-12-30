import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/messages/callEngine.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/features/nchat/calls/session/call_ice.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/settings/pages/voice_video_page.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/notification.dart';
import 'package:material_ui/material_ui.dart';
import 'package:awesome_notifications/awesome_notifications.dart';

Future<bool> _waitForNotification(int id, bool visible) async {
  final notifications = AwesomeNotifications();
  final elapsed = Stopwatch()..start();
  do {
    final active = await notifications.getAllActiveNotificationIdsOnStatusBar();
    if (active.contains(id) == visible) return true;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  } while (elapsed.elapsed < const Duration(seconds: 8));
  return false;
}

Future<void> _waitForPip(bool expected) async {
  final transitioned = Completer<void>();
  void changed() {
    if (CallNative.inPip.value == expected && !transitioned.isCompleted) {
      transitioned.complete();
    }
  }

  CallNative.inPip.addListener(changed);
  try {
    changed();
    await transitioned.future.timeout(const Duration(seconds: 30));
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 10),
    );
  } finally {
    CallNative.inPip.removeListener(changed);
  }
}

/// Run through server/device-calls.integration.cjs with two QA profiles.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final videoView = ValueNotifier<RTCVideoRenderer?>(null);
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(AppColors.dark),
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ValueListenableBuilder(
        valueListenable: videoView,
        builder: (_, renderer, _) => renderer == null
            ? const NChatVoiceVideoPage()
            : RTCVideoView(
                renderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              ),
      ),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  final loc = lookupAppLocalizations(const Locale('id'));
  CallNative.bind(loc, () {});
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    38763,
    timeout: const Duration(seconds: 10),
  );
  void send(Map<String, dynamic> data) => socket.writeln(jsonEncode(data));
  CallEngine? engine;
  NChatNativeCallService? nativeCall;
  AudioLease? focus;
  CallSessionLease? session;
  RemoteIceQueue? ice;
  Future<void> release() async {
    ice?.close();
    if (videoView.value != null) {
      await CallNative.autoPip(false);
      videoView.value = null;
    }
    await engine?.dispose();
    engine = null;
    await nativeCall?.stop();
    nativeCall = null;
    await focus?.release();
    focus = null;
    session?.release();
    session = null;
  }

  try {
    final native = NotificationService();
    await native.init(requestPermission: false);
    send({'event': 'ready'});
    await for (final line
        in socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(const Duration(seconds: 90))) {
      final data = jsonDecode(line) as Map<String, dynamic>;
      switch (data['action']) {
        case 'start':
          final video = data['video'] == true;
          final call = engine = CallEngine();
          final queue = ice = RemoteIceQueue(call.addRemoteCandidate);
          session = CallSessionManager.instance.reserveDirect(
            id: data['id'],
            title: 'NChat',
            video: video,
            restore: () {},
            leave: release,
          );
          if (session == null) throw StateError('session_busy');
          focus = await AudioSessionManager.instance.acquire(AudioUse.call);
          var muted = false;
          final service = nativeCall = NChatNativeCallService(
            lease: session!,
            controls: () => (
              muted: muted,
              canMute: call.connected,
              nextOutput: call.alternateOutput,
            ),
            toggleMic: () {
              call.setMicMuted(muted = !muted);
              nativeCall?.refresh();
            },
            selectOutput: call.selectOutput,
            showPeer: () => true,
          );
          call.onMediaChanged = service.refresh;
          if (focus == null || !await service.foreground(camera: video))
            throw StateError('audio_busy');
          call.onConnected = () {
            session?.connected();
            send({'event': 'connected'});
          };
          call.onRemoteVideo = () => send({'event': 'video'});
          call.onIceCandidate = (c) {
            if (c.candidate?.isNotEmpty == true)
              send({'event': 'candidate', 'data': c.toMap()});
          };
          // A shared emulator LAN must not request Remote Config or external STUN.
          await call.init(video: video, iceServers: const []);
          if (video) videoView.value = call.remoteRenderer;
          call.monitor(data['id'] as String);
          if (data['caller']) {
            final offer = await call.createOffer();
            send({'event': 'offer', 'data': offer.toMap()});
          } else {
            await call.setRemoteDescription(
              RTCSessionDescription(data['sdp'], 'offer'),
            );
            await queue.ready(0);
            session!.connecting();
            final answer = await call.createAnswer();
            send({'event': 'answer', 'data': answer.toMap()});
          }
        case 'answer':
          session!.connecting();
          await engine!.setRemoteDescription(
            RTCSessionDescription(data['sdp'], 'answer'),
          );
          await ice!.ready(0);
        case 'candidate':
          final c = data['data'];
          await ice!.add(
            0,
            RTCIceCandidate(c['candidate'], c['sdpMid'], c['sdpMLineIndex']),
          );
        case 'check':
          final call = engine!;
          if (!call.connected) throw StateError('not_connected');
          final deadline = DateTime.now().add(const Duration(seconds: 18));
          while (call.stats.up == 0 ||
              call.stats.down == 0 ||
              data['video'] == true && call.remoteRenderer.videoWidth == 0) {
            if (DateTime.now().isAfter(deadline))
              throw StateError('no_remote_media');
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
          final upload = call.stats.up, download = call.stats.down;
          final width = data['video'] == true
              ? call.remoteRenderer.videoWidth
              : 0;
          engine!.setMicMuted(true);
          engine!.setMicMuted(false);
          await engine!.selectOutput('speaker');
          if (!await _waitForNotification(9314, true)) {
            throw StateError('call_notification_missing');
          }
          if (data['video']) {
            await engine!.setCameraOff(true);
            if (!engine!.cameraOff) throw StateError('camera_not_released');
            await engine!.setCameraOff(false);
            if (engine!.cameraOff) throw StateError('camera_not_restored');
            await CallNative.autoPip(true);
          }
          send({
            'event': 'checked',
            'uploaded': upload,
            'downloaded': download,
            'remoteWidth': width,
            'route': engine!.route,
            'pip': await CallNative.supportsPip,
          });
        case 'background':
          if (data['video'] == true) await _waitForPip(true);
          final before = engine!.stats.sampleCount;
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (engine!.stats.sampleCount < before + 2 ||
              engine!.stats.down == 0 ||
              engine!.stats.up == 0) {
            if (DateTime.now().isAfter(deadline))
              throw StateError('no_background_media');
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
          send({
            'event': 'background',
            'pip': CallNative.inPip.value,
            'connected': engine!.connected,
            'visible': await _waitForNotification(9314, true),
          });
        case 'restored':
          await _waitForPip(false);
          send({'event': 'fullscreen', 'connected': engine!.connected});
        case 'end':
          await release();
          send({
            'event': 'ended',
            'cleared': await _waitForNotification(9314, false),
          });
        case 'notify':
          final id = data['id'] as String;
          await native.pushMessageNotification(
            conversationId: id,
            title: 'NChat',
            content: loc.ncMessage,
            payload: {
              'kind': 'message',
              'recipientUid': 'qa',
              'conversationId': id,
              'conversationKind': 'direct',
              'messageId': 'device',
              'sound': 'false',
              'vibration': 'false',
              'preview': 'false',
            },
          );
          final notificationId = native.messageNotificationId(id);
          final active = await _waitForNotification(notificationId, true);
          await native.cancelMessages(id);
          final cleared = await _waitForNotification(notificationId, false);
          send({
            'event': 'notification',
            'visible': active,
            'cleared': cleared,
          });
        case 'record':
          final mic = VoiceNoteRecorder(
            onInterrupted: (take) {
              if (take != null) unawaited(take.discard());
            },
            onPause: () {},
          );
          final state = await mic.start();
          if (state != VoiceRecordStart.started) throw StateError(state.name);
          await Future<void>.delayed(const Duration(milliseconds: 800));
          if (!await mic.setPaused(true) || !await mic.setPaused(false))
            throw StateError('pause_failed');
          await Future<void>.delayed(const Duration(milliseconds: 700));
          final note = await mic.stop();
          if (note == null) throw StateError('no_note');
          final file = File(note.path);
          final bytes = await file.length();
          await note.discard();
          send({
            'event': 'recorded',
            'bytes': bytes,
            'removed': !await file.exists(),
            'duration': note.durationMs,
          });
        case 'quit':
          return;
      }
    }
  } catch (error, stack) {
    send({
      'event': 'failed',
      'error': error.runtimeType.toString(),
      'at': stack.toString().split('\n').first,
    });
    debugPrint('NCHAT_DEVICE_ERROR $error');
  } finally {
    await release();
    CallNative.unbind();
    await socket.close();
  }
}
