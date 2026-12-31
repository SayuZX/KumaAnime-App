import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/media/controllers/video_controller.dart';
import 'package:kumaanime/features/nchat/media/repositories/video_positions.dart';
import 'package:kumaanime/features/nchat/media/viewers/video_viewer_page.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'media_grid.dart';
import 'transfer_control.dart';

class NChatMediaPlayer extends StatefulWidget {
  const NChatMediaPlayer({
    super.key,
    required this.url,
    this.download,
    this.viewOnceFile,
    required this.controls,
    this.onControlsChanged,
    this.bottomInset = 0,
  }) : preview = null,
       autoplay = true;

  const NChatMediaPlayer.preview({
    super.key,
    required File file,
    this.autoplay = false,
  }) : preview = file,
       url = '',
       download = null,
       controls = true,
       onControlsChanged = null,
       bottomInset = 0,
       viewOnceFile = null;

  final String url;
  final File? preview, viewOnceFile;
  final NChatDownload? download;
  final bool controls, autoplay;
  final ValueChanged<bool>? onControlsChanged;
  final double bottomInset;

  @override
  State<NChatMediaPlayer> createState() => _NChatMediaPlayerState();
}

class _NChatMediaPlayerState extends State<NChatMediaPlayer>
    with WidgetsBindingObserver {
  NChatVideoController? _session;
  int _generation = 0;
  bool _loading = false, _failed = false, _playing = false, _pip = false;
  bool _foreground = true, _current = true;
  bool get _visible => _current && (_foreground || _pip);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _start();
  }

  void _start() {
    final task = widget.download;
    if (task != null && (task.expired || task.paused) && task.file == null) {
      _loading = false;
      return;
    }
    unawaited(_load());
  }

  @override
  void didUpdateWidget(NChatMediaPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url ||
        widget.download != oldWidget.download ||
        widget.preview?.path != oldWidget.preview?.path ||
        widget.viewOnceFile?.path != oldWidget.viewOnceFile?.path) {
      ++_generation;
      unawaited(_release());
      _failed = _pip = false;
      _start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _session?.setVisible(_visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.detached) _pip = false;
    _session?.setVisible(_visible);
  }

  Future<void> _load() async {
    final generation = ++_generation;
    bool live() => mounted && generation == _generation;
    setState(() {
      _failed = false;
      _loading = true;
    });
    final task = widget.download;
    try {
      final file =
          widget.preview ??
          widget.viewOnceFile ??
          await task?.start(playback: true);
      if (!live()) return;
      if (task != null && file == null) {
        setState(() => _loading = false);
        return;
      }
      final source = file?.absolute.uri ?? mediaUri(widget.url);
      if (source == null ||
          source.host.endsWith('.invalid') ||
          file != null && (!await file.exists() || await file.length() == 0)) {
        throw const FormatException('invalid_video');
      }
      if (!live()) return;
      final accelerated = currentUserSettings?.hardwareAcceleration ?? true;
      for (final software in [if (accelerated) false, true]) {
        if (!live()) return;
        late final NChatVideoController session;
        bool active() => live() && identical(_session, session);
        session = NChatVideoController(
          source: source,
          software: software,
          positions: task == null || task.message.expiresAt != null
              ? null
              : VideoPositions(task.uid),
          positionId: task?.record.id ?? '',
          onFailure: () {
            if (active()) unawaited(_error());
          },
          onBusy: () {
            if (active())
              AppNotification.warning(
                AppLocalizations.of(context).ncmAudioBusy,
              );
          },
          onPlaying: (playing) {
            if (!active()) return;
            setState(() => _playing = playing);
            if (!playing && _visible && !_pip)
              widget.onControlsChanged?.call(true);
          },
        );
        session.setVisible(_visible);
        // Mount the texture before waiting for it; never gate the surface on
        // duration. No audio is requested until a decoded frame is available.
        setState(() => _session = session);
        try {
          await session.initialize();
        } on Exception catch (error) {
          if (!active()) return;
          if (software || file == null) rethrow;
          Logs.messages.log(
            'Video output retry (software): ${error.runtimeType}',
          );
          await _release();
          continue;
        }
        if (!active()) return;
        setState(() => _loading = false);
        if (widget.autoplay && _visible) await session.play();
        return;
      }
    } on Exception catch (error) {
      if (live()) await _error(error);
    } on UnsupportedError catch (error) {
      if (live()) await _error(error);
    } on ArgumentError catch (error) {
      if (live()) await _error(error);
    } on StateError catch (error) {
      if (live()) await _error(error);
    }
  }

  Future<void> _release() async {
    final session = _session;
    _session = null;
    _playing = false;
    if (session != null) await session.close();
  }

  Future<void> _error([Object? error]) async {
    if (!mounted || _failed) return;
    ++_generation;
    Logs.messages.log('Video unavailable: ${error?.runtimeType ?? 'output'}');
    setState(() {
      _failed = true;
      _loading = false;
    });
    await _release();
  }

  @override
  void dispose() {
    ++_generation;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final task = widget.download;
    final session = _session;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (session != null)
          NChatVideoPage(
            key: ObjectKey(session),
            session: session,
            controls: widget.controls,
            playing: _playing,
            preview: widget.preview != null,
            private: widget.viewOnceFile != null,
            bottomInset: widget.bottomInset,
            onControlsChanged: widget.onControlsChanged,
            onPipChanged: (active) {
              _pip = active;
              session.setVisible(_visible);
            },
          ),
        if (_loading || session == null) ...[
          if (task != null)
            IgnorePointer(
              child: NChatMediaThumbnail(
                room: task.room,
                message: task.message,
                thumbnailOnly: true,
                fit: BoxFit.contain,
              ),
            ),
          if (_failed)
            Center(
              child: Material(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Padding(
                  padding: AppSpacing.cardInsetsCompact,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l.nvpFormat,
                        textAlign: TextAlign.center,
                        style: AppTypography.body.copyWith(
                          color: AppTokens.overlayIcon,
                        ),
                      ),
                      AppButton.text(label: l.retry, onPressed: _load),
                    ],
                  ),
                ),
              ),
            )
          else if (task != null && session == null)
            ListenableBuilder(
              listenable: task,
              builder: (context, _) {
                if (task.file != null && _loading ||
                    _loading && !task.running && !task.paused && !task.failed) {
                  return const Center(
                    child: AppLoading(color: AppTokens.overlayIcon),
                  );
                }
                if (task.file != null)
                  return Center(
                    child: AppIconButton(
                      icon: AppIcons.play,
                      tooltip: l.ncmPlay,
                      color: AppTokens.overlayIcon,
                      onPressed: _load,
                    ),
                  );
                return NChatViewerTransfer(task: task, onStart: _load);
              },
            )
          else
            const Center(child: AppLoading(color: AppTokens.overlayIcon)),
        ],
      ],
    );
  }
}
