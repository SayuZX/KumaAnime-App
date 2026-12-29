import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:media_kit_video/media_kit_video.dart' as video;

import 'transfer_control.dart';

class NChatMediaPlayer extends StatefulWidget {
  const NChatMediaPlayer({
    super.key,
    required this.url,
    this.download,
    required this.controls,
  }) : preview = null;

  const NChatMediaPlayer.preview({super.key, required File file})
      : preview = file, url = '', download = null, controls = true;

  final String url;
  final File? preview;
  final NChatDownload? download;
  final bool controls;

  @override
  State<NChatMediaPlayer> createState() => _NChatMediaPlayerState();
}

class _NChatMediaPlayerState extends State<NChatMediaPlayer> with WidgetsBindingObserver {
  kit.Player? _player;
  video.VideoController? _surface;
  final _subscriptions = <StreamSubscription<Object?>>[];
  AudioLease? _lease;
  int _request = 0;
  bool _loading = true;
  bool _failed = false;
  bool _foreground = true;
  bool _current = true;
  bool _acquiring = false;
  bool _disposing = false;

  bool get _visible => mounted && !_disposing && _foreground && _current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.download?.expired == true || widget.download?.paused == true) {
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    if (!_current) unawaited(_pause());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) unawaited(_pause());
  }

  Future<void> _load() async {
    if (!_loading) setState(() { _failed = false; _loading = true; });
    final task = widget.download;
    try {
      final file = widget.preview ?? await task?.start(playback: true);
      if (!mounted) return;
      if (task != null && file == null) {
        setState(() => _loading = false);
        return;
      }
      // Only legacy standalone viewers have a real URL and no room task.
      final legacy = file == null ? mediaUri(widget.url) : null;
      if (file == null && (legacy == null || legacy.host.endsWith('.invalid'))) {
        throw const FormatException('invalid_video');
      }
      kit.MediaKit.ensureInitialized();
      final player = _player = kit.Player(configuration: kit.PlayerConfiguration(
        protocolWhitelist: file != null ? const ['file'] : const ['https', 'tls', 'tcp'],
      ));
      final surface = _surface = video.VideoController(player);
      final ready = Completer<bool>();
      void update(Object? _) {
        if (!ready.isCompleted && (player.state.width ?? 0) > 0 && player.state.duration > Duration.zero) {
          ready.complete(true);
        }
      }
      _subscriptions.addAll([
        player.stream.width.listen(update),
        player.stream.duration.listen(update),
        player.stream.completed.listen((completed) {
          if (completed && _player == player) unawaited(_pause());
        }),
        player.stream.error.listen((_) {
          if (!ready.isCompleted) {
            ready.complete(false);
          } else if (!_disposing && player == _player) {
            unawaited(_error());
          }
        }),
      ]);
      await surface.platform.future.timeout(const Duration(seconds: 15));
      if (!mounted || _player != player) return;
      final platform = player.platform;
      if (platform is kit.NativePlayer) {
        await Future.wait([
          platform.setProperty('sub-auto', 'no'),
          platform.setProperty('audio-file-auto', 'no'),
          platform.setProperty('ytdl', 'no'),
          platform.setProperty('cache-on-disk', 'no'),
          platform.setProperty('access-references', 'no'),
        ]);
      }
      if (!mounted || _player != player) return;
      await player.open(kit.Media((file?.uri ?? legacy!).toString()), play: false);
      update(null);
      if (!await ready.future.timeout(const Duration(seconds: 15))) throw const FormatException('unplayable_video');
      if (!mounted || _player != player) return;
      setState(() => _loading = false);
      if (widget.preview == null) await _play();
    } on Exception {
      await _error();
    } on StateError {
      await _error();
    } on UnsupportedError {
      await _error();
    }
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    _surface = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    ++_request;
    final lease = _lease;
    _lease = null;
    try {
      await player?.dispose();
    } finally {
      await lease?.release();
    }
  }

  Future<void> _error() async {
    if (_disposing || _failed) return;
    setState(() { _failed = true; _loading = false; });
    await _release();
  }

  Future<void> _play() async {
    final player = _player;
    if (_acquiring || !_visible || player == null || _lease?.isActive == true) return;
    _acquiring = true;
    final request = ++_request;
    bool current() => _visible && request == _request && player == _player;
    try {
      final stale = _lease;
      _lease = null;
      await stale?.release();
      if (!current()) return;
      final lease = await AudioSessionManager.instance.acquire(
        AudioUse.video,
        onInterrupt: () async {
          if (player == _player) await player.pause();
        },
        onResume: () async {
          if (current()) await player.play();
        },
      );
      if (!current() || lease == null || !lease.isActive) {
        await lease?.release();
        if (current() && lease == null) AppNotification.warning(AppLocalizations.of(context).ncmAudioBusy);
        return;
      }
      _lease = lease;
      if (player.state.completed) await player.seek(Duration.zero);
      if (current() && lease.isActive) await player.play();
    } on Exception {
      if (current()) await _error();
    } finally {
      _acquiring = false;
    }
  }

  Future<void> _pause() async {
    ++_request;
    final lease = _lease;
    _lease = null;
    try {
      if (lease != null) await _player?.pause();
    } on Exception {
      await _error();
    } finally {
      await lease?.release();
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final player = _player;
    final task = widget.download;
    if (_failed) {
      return Center(child: AppButton.text(label: l.retry, onPressed: _load));
    }
    if (_loading || player == null) {
      const loading = Center(child: AppLoading(color: AppTokens.overlayIcon));
      if (task == null) return loading;
      return ListenableBuilder(
        listenable: task,
        builder: (_, _) => task.file != null || _loading && !task.running
            ? loading
            : NChatViewerTransfer(task: task, onStart: _load),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(child: video.Video(
          controller: _surface!,
          controls: null,
          pauseUponEnteringBackgroundMode: false,
          subtitleViewConfiguration: const video.SubtitleViewConfiguration(visible: false),
        )),
        if (widget.controls)
          Align(
            alignment: const Alignment(0, .45),
            child: SafeArea(
              child: Padding(
                padding: AppSpacing.cardInsets,
                child: Material(
                  color: context.appColors.sheet,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: Row(
                    children: [
                      StreamBuilder<bool>(
                        stream: player.stream.playing,
                        initialData: player.state.playing,
                        builder: (context, snapshot) {
                          final playing = snapshot.data == true;
                          return AppIconButton(
                            icon: playing ? AppIcons.pause : AppIcons.play,
                            tooltip: playing ? l.ncmPause : l.ncmPlay,
                            onPressed: playing ? _pause : _play,
                          );
                        },
                      ),
                      Expanded(
                        child: StreamBuilder<Duration>(
                          stream: player.stream.position,
                          initialData: player.state.position,
                          builder: (context, snapshot) {
                            final total = player.state.duration.inMilliseconds;
                            final elapsed = (snapshot.data ?? Duration.zero).inMilliseconds.clamp(0, total);
                            return Row(
                              children: [
                                Expanded(child: Slider(
                                  value: elapsed.toDouble(),
                                  max: total > 0 ? total.toDouble() : 1,
                                  onChanged: total <= 0 ? null : (v) => player.seek(Duration(milliseconds: v.round())),
                                )),
                                Flexible(child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('${nchatElapsedLabel(elapsed)} / ${nchatElapsedLabel(total)}', style: context.appColors.typography.caption),
                                )),
                                const SizedBox(width: AppSpacing.sm),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
