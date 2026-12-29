import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/services/video_controller_engine_adapter.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class NChatMediaPlayer extends StatefulWidget {
  const NChatMediaPlayer({
    super.key,
    required this.url,
    this.download,
    required this.controls,
  });
  final String url;
  final NChatDownload? download;
  final bool controls;

  @override
  State<NChatMediaPlayer> createState() => _NChatMediaPlayerState();
}

class _NChatMediaPlayerState extends State<NChatMediaPlayer>
    with WidgetsBindingObserver {
  VideoControllerEngineAdapter? _player;
  AudioLease? _lease;
  int _request = 0;
  bool _loading = true;
  bool _failed = false;
  bool _foreground = true;
  bool _current = true;
  bool _started = false;
  bool _acquiring = false;
  bool _disposing = false;

  bool get _visible => mounted && !_disposing && _foreground && _current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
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
    if (!_loading)
      setState(() {
        _failed = false;
        _loading = true;
      });
    final task = widget.download;
    try {
      final file = await task?.start(playback: true);
      if (!mounted) return;
      if (task != null && file == null) {
        setState(() {
          _failed = true;
          _loading = false;
        });
        return;
      }
      final controller = _player = VideoControllerEngineAdapter(
        Platform.isAndroid ? BetterPlayerWrapper() : FvpWrapper(),
        ownsController: true,
        supportsPip: false,
      );
      await controller.load(
        NovaMediaSource(url: file?.path ?? widget.url, offline: file != null),
      );
      if (!mounted || _player != controller) return;
      controller.snapshot.addListener(_watch);
      setState(() => _loading = false);
      if (controller.snapshot.value.isInitialized) {
        _started = true;
        await _play();
      }
    } on Exception {
      if (mounted) await _error();
    } on StateError {
      if (mounted) await _error();
    }
  }

  void _watch() {
    final value = _player?.snapshot.value;
    if (value == null) return;
    if (value.hasError) {
      unawaited(_error());
    } else if (value.isInitialized && !_started) {
      _started = true;
      unawaited(_play());
    } else if (value.status == NovaPlaybackStatus.completed && _lease != null) {
      unawaited(_pause());
    }
  }

  Future<void> _error() async {
    final player = _player;
    _started = false;
    player?.snapshot.removeListener(_watch);
    _player = null;
    if (mounted && !_disposing)
      setState(() {
        _failed = true;
        _loading = false;
      });
    await _pause();
    await player?.dispose();
  }

  Future<void> _play() async {
    final controller = _player;
    if (_acquiring ||
        !_visible ||
        controller == null ||
        !controller.snapshot.value.isInitialized ||
        _lease?.isActive == true)
      return;
    _acquiring = true;
    try {
      final stale = _lease;
      if (stale != null) {
        final request = ++_request;
        _lease = null;
        await stale.release();
        if (!_visible || request != _request || controller != _player) return;
      }
      await _acquire(controller);
    } on Exception {
      if (mounted && _player == controller) await _error();
    } finally {
      _acquiring = false;
    }
  }

  Future<void> _acquire(VideoControllerEngineAdapter controller) async {
    final request = ++_request;
    final lease = await AudioSessionManager.instance.acquire(
      AudioUse.video,
      onInterrupt: () async {
        if (mounted && controller == _player) await controller.pause();
      },
      onResume: () async {
        if (_visible && controller == _player && request == _request)
          await controller.play();
      },
    );
    if (!_visible ||
        request != _request ||
        controller != _player ||
        lease == null ||
        !lease.isActive) {
      await lease?.release();
      if (lease == null && mounted && _visible && request == _request) {
        AppNotification.warning(AppLocalizations.of(context).ncmAudioBusy);
      }
      return;
    }
    _lease = lease;
    if (controller.snapshot.value.status == NovaPlaybackStatus.completed)
      await controller.seekTo(Duration.zero);
    if (_visible &&
        controller == _player &&
        request == _request &&
        lease.isActive) {
      await controller.play();
    }
  }

  Future<void> _pause() async {
    ++_request;
    final lease = _lease;
    _lease = null;
    try {
      if (lease != null) await _player?.pause();
    } on Exception {
      if (mounted) await _error();
    } finally {
      await lease?.release();
    }
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    _player?.snapshot.removeListener(_watch);
    final player = _player;
    unawaited(
      _pause().whenComplete(() async {
        await player?.dispose();
      }),
    );
    _player = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final player = _player;
    final task = widget.download;
    if (_failed)
      return Center(
        child: AppButton.text(label: l.retry, onPressed: _load),
      );
    if (_loading || player == null) {
      if (task == null)
        return const Center(child: AppLoading(color: AppTokens.overlayIcon));
      return Center(
        child: ListenableBuilder(
          listenable: task,
          builder: (_, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (task.progress == null || task.file != null)
                const AppLoading(color: AppTokens.overlayIcon)
              else
                CircularProgressIndicator(value: task.progress),
              if (task.running)
                AppIconButton(
                  icon: AppIcons.cancel01,
                  color: AppTokens.overlayIcon,
                  tooltip: l.ncCancel,
                  onPressed: task.cancel,
                ),
            ],
          ),
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(child: player.buildVideoSurface(context)),
        if (widget.controls)
          Align(
            alignment: const Alignment(0, .45),
            child: SafeArea(
              child: Padding(
                padding: AppSpacing.cardInsets,
                child: Material(
                  color: context.appColors.sheet,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  child: ValueListenableBuilder<NovaPlaybackSnapshot>(
                    valueListenable: player.snapshot,
                    builder: (_, value, _) {
                      final total = value.duration.inMilliseconds;
                      final elapsed = value.position.inMilliseconds.clamp(
                        0,
                        total,
                      );
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIconButton(
                            icon: value.isPlaying || value.isBuffering
                                ? AppIcons.pause
                                : AppIcons.play,
                            tooltip: value.isPlaying || value.isBuffering
                                ? l.ncmPause
                                : l.ncmPlay,
                            onPressed: value.isPlaying || value.isBuffering
                                ? _pause
                                : _play,
                          ),
                          Flexible(
                            child: Slider(
                              value: elapsed.toDouble(),
                              max: total > 0 ? total.toDouble() : 1,
                              onChanged: total > 0
                                  ? (v) => player.seekTo(
                                      Duration(milliseconds: v.round()),
                                    )
                                  : null,
                            ),
                          ),
                          Text(
                            '${formatNovaTimecode(value.position)} / ${formatNovaTimecode(value.duration)}',
                            style: context.appColors.typography.caption,
                          ),
                          const SizedBox(width: AppSpacing.md),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
