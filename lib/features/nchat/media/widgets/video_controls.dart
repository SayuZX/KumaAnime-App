import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mib;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as kit;

import '../controllers/video_controller.dart';
import '../preparation.dart';

class NChatVideoControls extends StatefulWidget {
  const NChatVideoControls({
    super.key,
    required this.session,
    required this.onInteraction,
    required this.onMute,
    required this.onFit,
    required this.fit,
    this.onPip,
    this.bottomInset = 0,
    this.preview = false,
    this.private = false,
  });

  final NChatVideoController session;
  final ValueChanged<bool> onInteraction;
  final VoidCallback onMute, onFit;
  final VoidCallback? onPip;
  final BoxFit fit;
  final double bottomInset;
  final bool preview, private;

  @override
  State<NChatVideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<NChatVideoControls> {
  static const _speeds = [.5, .75, 1.0, 1.25, 1.5, 1.75, 2.0];
  kit.Player get _player => widget.session.player;
  Duration? _scrub;
  Timer? _throttle;
  int? _requested;
  bool _decoding = false;
  Uint8List? _frame;
  // Keep only a few nearby samples. A fast drag must not queue hundreds of
  // MediaMetadataRetriever/AVAssetImageGenerator calls behind the pointer.
  final _frames = <int, Uint8List>{};
  int _bytes = 0;

  @override
  void dispose() {
    _throttle?.cancel();
    super.dispose();
  }

  void _updateScrub(double value) {
    final position = Duration(milliseconds: value.round());
    setState(() => _scrub = position);
    if (!widget.session.source.isScheme('file') || widget.private) return;
    final slot = position.inMilliseconds ~/ 500;
    if (_requested == slot) return;
    _requested = slot;
    final hit = _frames[slot];
    if (hit != null) {
      _frame = hit;
    } else if (!_decoding && !(_throttle?.isActive ?? false)) {
      _throttle = Timer(const Duration(milliseconds: 85), _sample);
    }
  }

  Future<void> _sample() async {
    final slot = _requested;
    if (!mounted || slot == null || _frames.containsKey(slot)) return;
    _decoding = true;
    try {
      final bytes = await MediaPreparation.videoFrame(
        File.fromUri(widget.session.source),
        Duration(milliseconds: slot * 500),
      );
      if (!mounted || bytes == null || bytes.isEmpty || bytes.length > mib)
        return;
      while (_frames.length >= 8 || _bytes + bytes.length > mib) {
        _bytes -= _frames.remove(_frames.keys.first)!.length;
      }
      _frames[slot] = bytes;
      _bytes += bytes.length;
      if (slot == _requested) setState(() => _frame = bytes);
    } on Exception {
      // Seeking remains available if the container has no extractable cover.
    } finally {
      _decoding = false;
      if (mounted && _requested != null && slot != _requested) {
        _throttle = Timer(const Duration(milliseconds: 85), _sample);
      }
    }
  }

  void _seek(double value) {
    _throttle?.cancel();
    _requested = null;
    setState(() {
      _scrub = null;
      _frame = null;
    });
    widget.onInteraction(false);
    unawaited(_player.seek(Duration(milliseconds: value.round())));
  }

  void _speed() {
    widget.onInteraction(false);
    final next = (_speeds.indexOf(_player.state.rate) + 1) % _speeds.length;
    unawaited(_player.setRate(_speeds[next]));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    const ink = AppTokens.overlayIcon;
    final player = _player;
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxHeight - widget.bottomInset < 300;
        final privateFrame = _frame;
        final scrubbing = _scrub != null;
        final bottom = widget.bottomInset;
        final row = Row(
          children: [
            StreamBuilder<bool>(
              stream: player.stream.playing,
              initialData: player.state.playing,
              builder: (context, state) {
                final playing = state.data == true;
                return AppIconButton(
                  icon: playing ? AppIcons.pause : AppIcons.play,
                  color: ink,
                  tooltip: playing ? loc.ncmPause : loc.ncmPlay,
                  onPressed: playing
                      ? widget.session.pause
                      : widget.session.play,
                );
              },
            ),
            Expanded(child: _clock()),
            StreamBuilder<double>(
              stream: player.stream.volume,
              initialData: player.state.volume,
              builder: (context, snap) {
                final muted = snap.data == 0;
                return AppIconButton(
                  color: ink,
                  icon: muted ? AppIcons.volumeOff : AppIcons.volumeHigh,
                  tooltip: muted ? loc.ncmUnmute : loc.audioMute,
                  onPressed: widget.onMute,
                );
              },
            ),
            StreamBuilder<double>(
              stream: player.stream.rate,
              initialData: player.state.rate,
              builder: (context, snap) {
                final label =
                    '${snap.data!.toString().replaceFirst(RegExp(r'\.0$'), '')}×';
                return Tooltip(
                  message: loc.bcPlaybackSpeed,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ink,
                      minimumSize: const Size.square(AppSpacing.touchTarget),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                    ),
                    onPressed: _speed,
                    child: SizedBox(
                      width: AppSpacing.buttonHeight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (!widget.preview)
              AppIconButton(
                icon: widget.fit == BoxFit.contain
                    ? AppIcons.maximize01
                    : widget.fit == BoxFit.cover
                    ? AppIcons.minimize01
                    : AppIcons.fitToScreen,
                tooltip: switch (widget.fit) {
                  BoxFit.contain => loc.ncmFill,
                  BoxFit.cover => loc.ncmOriginalSize,
                  _ => loc.ncmFit,
                },
                color: ink,
                onPressed: widget.onFit,
              ),
            if (widget.onPip != null)
              AppIconButton(
                icon: AppIcons.pictureInPictureOn,
                color: ink,
                tooltip: loc.directPip,
                onPressed: widget.onPip,
              ),
          ],
        );
        return Stack(
          alignment: Alignment.center,
          children: [
            if (scrubbing && !compact && privateFrame != null)
              Positioned(
                bottom: bottom + AppSpacing.touchTarget * 2 + AppSpacing.lg,
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Image.memory(
                      privateFrame,
                      height: 84,
                      width: 136,
                      fit: BoxFit.contain,
                      cacheWidth: 272,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              bottom: bottom,
              start: 0,
              end: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      NChatTokens.mediaScrim,
                      NChatTokens.mediaScrim,
                    ],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _timeline(loc),
                        LayoutBuilder(
                          builder: (context, limits) => limits.maxWidth < 290
                              ? SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: SizedBox(width: 300, child: row),
                                )
                              : row,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _clock() => StreamBuilder<Duration>(
    stream: _player.stream.position,
    initialData: _player.state.position,
    builder: (context, snap) {
      final elapsed = (_scrub ?? snap.data!).inMilliseconds;
      final total = _player.state.duration.inMilliseconds;
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '${nchatElapsedLabel(elapsed)} / ${nchatElapsedLabel(total)}',
            style: AppTypography.caption.copyWith(color: AppTokens.overlayIcon),
          ),
        ),
      );
    },
  );

  Widget _timeline(AppLocalizations loc) => StreamBuilder<Duration>(
    stream: _player.stream.buffer,
    initialData: _player.state.buffer,
    builder: (context, buffer) => StreamBuilder<Duration>(
      stream: _player.stream.position,
      initialData: _player.state.position,
      builder: (context, position) {
        final duration = _player.state.duration.inMilliseconds.toDouble();
        if (duration <= 0)
          return const SizedBox(height: AppSpacing.touchTarget);
        final elapsed = (_scrub ?? position.data!).inMilliseconds
            .clamp(0, duration)
            .toDouble();
        final buffered = widget.session.source.isScheme('file')
            ? duration
            : buffer.data!.inMilliseconds.clamp(elapsed, duration).toDouble();
        return Semantics(
          label: loc.musicPlayerSeek,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: AppTokens.overlayIcon,
              inactiveTrackColor: AppTokens.overlayIcon.withValues(alpha: .2),
              secondaryActiveTrackColor: AppTokens.overlayIcon.withValues(
                alpha: .45,
              ),
              thumbColor: AppTokens.overlayIcon,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: elapsed,
              max: duration,
              secondaryTrackValue: buffered,
              semanticFormatterCallback: (v) => nchatElapsedLabel(v.round()),
              onChangeStart: (v) {
                widget.onInteraction(true);
                _updateScrub(v);
              },
              onChanged: _updateScrub,
              onChangeEnd: _seek,
            ),
          ),
        );
      },
    ),
  );
}
