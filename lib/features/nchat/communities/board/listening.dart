import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A party plays only the file approved in the system picker. The catalogue
/// player stays paused and retains its queue while the party has audio focus.
class PartyListening extends StatefulWidget {
  const PartyListening({
    super.key,
    required this.path,
    required this.clock,
    required this.onEnd,
  });
  final String path;
  final ValueNotifier<Duration> clock;
  final VoidCallback onEnd;

  @override
  State<PartyListening> createState() => _PartyListeningState();
}

class _PartyListeningState extends State<PartyListening>
    with WidgetsBindingObserver {
  final _focus = MediaAudioCoordinator.instance;
  final _player = AudioPlayer();
  late final StreamSubscription<void> _complete;
  bool _loading = true;
  bool _playing = false;
  bool _failed = false;
  bool _foreground = true;
  bool _seeking = false;
  Duration? _length;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.clock.addListener(_sync);
    _focus.registerVideoPauser(_pause, capture: _capturePlayback);
    _complete = _player.onPlayerComplete.listen((_) {
      if (mounted) widget.onEnd();
    });
    unawaited(_play(load: true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && (_playing || _loading)) unawaited(_pause());
  }

  Future<void> Function()? _capturePlayback() {
    if (!_playing || !_foreground) return null;
    final generation = _generation;
    return () async {
      if (mounted && _foreground && !_failed && generation + 1 == _generation) {
        await _play(load: false);
      }
    };
  }

  Future<void> _pause() async {
    _generation++;
    if (!mounted) return;
    setState(() {
      _playing = false;
      _loading = false;
    });
    try {
      await _player.pause();
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _play({required bool load}) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
    });
    bool active() => mounted && generation == _generation && _foreground;
    try {
      if (!await _focus.claimForPlayback(_pause) || !active()) return;
      if (load) {
        await _player.setSource(DeviceFileSource(widget.path));
        if (!active()) return;
        _length = await _player.getDuration();
      }
      if (!active()) return;
      final position = widget.clock.value;
      if (_length != null && position >= _length!) {
        widget.onEnd();
        return;
      }
      if (position > Duration.zero) await _player.seek(position);
      if (!active()) return;
      await _player.resume();
      if (active()) setState(() => _playing = true);
    } on Exception {
      if (active()) setState(() => _failed = true);
    } finally {
      if (mounted && generation == _generation)
        setState(() => _loading = false);
    }
  }

  Future<void> _sync() async {
    if (_length != null && widget.clock.value >= _length!) {
      widget.onEnd();
      return;
    }
    if (!_foreground || !_playing || _seeking || _loading) return;
    _seeking = true;
    try {
      final position = await _player.getCurrentPosition();
      if (!mounted || !_playing || position == null) return;
      if ((widget.clock.value - position).abs() >
          const Duration(milliseconds: 1250)) {
        await _player.seek(widget.clock.value);
      }
    } on Exception {
      if (!mounted) return;
      await _pause();
      if (mounted) setState(() => _failed = true);
    } finally {
      _seeking = false;
    }
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    widget.clock.removeListener(_sync);
    _complete.cancel();
    _focus.unregisterVideoPauser(_pause);
    unawaited(
      _player.dispose().whenComplete(() => _focus.finishPlayback(_pause)),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(
          AppIcons.headphones,
          color: context.appColors.accent,
          size: AppIconSize.lg,
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_failed)
          Text(
            loc.watchPlaybackFailed,
            style: context.appColors.typography.bodySub,
          )
        else
          ValueListenableBuilder<Duration>(
            valueListenable: widget.clock,
            builder: (context, clock, child) => Text(
              '${clock.inMinutes}:${(clock.inSeconds % 60).toString().padLeft(2, '0')}',
              style: context.appColors.typography.title,
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton.primary(
          icon: _playing ? AppIcons.pause : AppIcons.play,
          loading: _loading,
          label: _failed
              ? loc.retry
              : _playing
              ? context.spaceText('Pause', 'Jeda')
              : context.spaceText('Catch up', 'Ikuti waktu bersama'),
          onPressed: _loading
              ? null
              : _playing
              ? _pause
              : () => _play(load: _failed || _length == null),
        ),
      ],
    );
  }
}
