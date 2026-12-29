import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart' as audio;
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/microphone_levels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../controllers/settings.dart';

/// No peer connection or file: local camera track and a discarded PCM stream.
class CapturePreview extends StatefulWidget {
  const CapturePreview({super.key});
  @override
  State<CapturePreview> createState() => _CapturePreviewState();
}

class _CapturePreviewState extends State<CapturePreview>
    with WidgetsBindingObserver {
  final settings = NChatSettings.instance;
  final amplitude = ValueNotifier<double>(0);
  AudioLease? lease;
  RTCVideoRenderer? renderer;
  MediaStream? camera;
  audio.AudioRecorder? recorder;
  StreamSubscription<audio.Amplitude>? levels;
  StreamSubscription<List<int>>? pcm;
  Future<void>? capture;
  Future<void>? shutdown;
  bool starting = false, active = false;
  bool previewFront = true;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden)
      unawaited(stop());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && active) unawaited(stop());
  }

  Future<void> start() async {
    if (starting || active || shutdown != null) return;
    setState(() => starting = true);
    final ticket = ++revision;
    var failed = false;
    try {
      final permissions = await [
        Permission.camera,
        Permission.microphone,
      ].request();
      if (!mounted || ticket != revision) return;
      if (permissions.values.any((p) => !p.isGranted))
        throw StateError('capture_denied');
      final acquired = await AudioSessionManager.instance.acquire(
        AudioUse.recording,
        onInterrupt: () => stop(interrupted: true),
      );
      if (!mounted || ticket != revision) {
        unawaited(acquired?.release());
        return;
      }
      if (acquired == null || !acquired.isActive)
        throw StateError('capture_busy');
      lease = acquired;
      await (capture = _open(ticket));
      if (mounted && ticket == revision) setState(() => active = true);
    } catch (error) {
      if (mounted && ticket == revision) {
        failed = true;
        AppNotification.error(AppLocalizations.of(context).nsTestError);
      }
    } finally {
      capture = null;
      if (failed) await stop();
      if (mounted && ticket == revision) setState(() => starting = false);
    }
  }

  Future<void> _open(int ticket) async {
    final surface = renderer = RTCVideoRenderer();
    await surface.initialize();
    if (ticket != revision) return;
    final facing = settings.text('cameraFacing');
    previewFront = facing == 'user';
    camera = await navigator.mediaDevices.getUserMedia({
      'video': {'facingMode': facing, 'width': 640, 'height': 360},
      'audio': false,
    });
    if (ticket != revision) return;
    surface.srcObject = camera;
    final mic = recorder = audio.AudioRecorder();
    final data = await mic.startStream(
      audio.RecordConfig(
        encoder: audio.AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: settings.flag('autoGain'),
        noiseSuppress: settings.flag('noiseSuppression'),
        echoCancel: settings.flag('echoCancellation'),
      ),
    );
    pcm = data.listen(null, onError: (Object error) => unawaited(stop()));
    levels =
        microphoneLevels(
          mic.getAmplitude,
          interval: const Duration(milliseconds: 100),
        ).listen((reading) {
          if (mounted && ticket == revision && reading.current.isFinite)
            amplitude.value = ((reading.current + 54) / 54).clamp(0, 1);
        }, onError: (Object error) => unawaited(stop()));
  }

  Future<void> stop({bool interrupted = false}) =>
      shutdown ??= _close(interrupted).whenComplete(() => shutdown = null);
  Future<void> _close(bool interrupted) async {
    revision++;
    if (mounted && (active || starting))
      setState(() {
        active = false;
        starting = false;
      });
    try {
      try {
        await capture;
      } catch (_) {
        /* start reports device failures */
      }
      await levels?.cancel();
      levels = null;
      await pcm?.cancel();
      pcm = null;
      await recorder?.dispose();
      recorder = null;
    } finally {
      try {
        for (final track in camera?.getTracks() ?? const <MediaStreamTrack>[]) {
          await track.stop();
        }
        await camera?.dispose();
        camera = null;
        await renderer?.dispose();
        renderer = null;
      } finally {
        final acquired = lease;
        lease = null;
        if (!interrupted) unawaited(acquired?.release());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    active = false;
    starting = false;
    unawaited(stop());
    amplitude.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return NChatSettingsSection(
      label: l.nsMediaTest,
      footer: l.nsTestHint,
      children: [
        if (active) ...[
          AspectRatio(
            aspectRatio: 16 / 9,
            child: RTCVideoView(renderer!, mirror: previewFront),
          ),
          Padding(
            padding: AppSpacing.cardInsets,
            child: ValueListenableBuilder<double>(
              valueListenable: amplitude,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                semanticsLabel: l.nsMicrophone,
              ),
            ),
          ),
        ],
        NChatSettingsRow(
          label: active ? l.nsStopTest : l.nsStartTest,
          icon: AppIcons.mic01,
          onTap: starting
              ? null
              : active
              ? () => stop()
              : start,
          trailing: starting ? const AppLoading() : null,
        ),
      ],
    );
  }
}
