import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/commons/systemBars.dart' as bars;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/player/services/pip_orientation_service.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as video;

import '../controllers/video_controller.dart';
import '../widgets/video_controls.dart';

class NChatVideoPage extends StatefulWidget {
  const NChatVideoPage({
    super.key,
    required this.session,
    required this.controls,
    required this.playing,
    required this.preview,
    required this.private,
    required this.bottomInset,
    required this.onControlsChanged,
    required this.onPipChanged,
  });

  final NChatVideoController session;
  final bool controls, playing, preview, private;
  final double bottomInset;
  final ValueChanged<bool>? onControlsChanged;
  final ValueChanged<bool> onPipChanged;

  @override
  State<NChatVideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<NChatVideoPage> {
  final _viewport = PipOrientationService();
  final _hint = ValueNotifier<String?>(null);
  Timer? _hintTimer, _hide;
  StreamSubscription<bool>? _pipSubscription;
  bool _pip = false, _entering = false, _seeking = false;
  bool _supportsPip = false, _attached = false;
  BoxFit _fit = BoxFit.contain;
  double _savedVolume = 100, _brightness = .5, _volume = 100;
  bool get _mobile => Platform.isAndroid || Platform.isIOS;
  bool get _fullscreen => _mobile && !widget.preview;
  NChatVideoController get _session => widget.session;

  @override
  void initState() {
    super.initState();
    if (_fullscreen && _session.ready) _attach();
    _autoHide();
  }

  void _attach() {
    unawaited(_setup());
    if (Platform.isAndroid && !widget.private) {
      _pipSubscription = bars.pipChanges.listen(_pipEvent);
    }
  }

  Future<void> _setup() async {
    _attached = true;
    // Let the OS follow rotation, including portrait camera clips. Do not
    // force landscape for rotated video or on tablets in split-screen.
    await SystemChrome.setPreferredOrientations(
      _viewport.defaultExitOrientations,
    );
    if (!mounted) return;
    _brightness = await _viewport.readBrightness(_brightness);
    if (!mounted ||
        !Platform.isAndroid ||
        widget.private ||
        DeviceProtection.instance.policy.recents ||
        DeviceProtection.instance.sensitiveActive)
      return;
    try {
      final available = await const MethodChannel('kumaanime.app/utils')
          .invokeMethod<bool>('supportsPip');
      if (mounted && available == true) setState(() => _supportsPip = true);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  void _pipEvent(bool active) {
    if (!mounted || !_entering && !_pip || _pip == active) return;
    _entering = false;
    setState(() => _pip = active);
    widget.onPipChanged(active);
    widget.onControlsChanged?.call(!active);
    if (!active) _autoHide();
  }

  Future<void> _enterPip() async {
    if (_entering || _pip) return;
    _entering = true;
    widget.onPipChanged(true);
    final accepted = await bars.enterPip();
    if (!mounted || _pip) return;
    if (accepted) {
      _pipEvent(true);
    } else {
      _entering = false;
      widget.onPipChanged(false);
      AppNotification.warning(AppLocalizations.of(context).nvpPipFailed);
    }
  }

  @override
  void didUpdateWidget(NChatVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_fullscreen && _session.ready && !_attached) _attach();
    if (oldWidget.playing != widget.playing ||
        oldWidget.controls != widget.controls) {
      _autoHide();
      if (_fullscreen && !_pip && oldWidget.controls != widget.controls) {
        unawaited(
          widget.controls ? bars.showSystemBars() : bars.hideSystemBars(),
        );
      }
    }
  }

  void _autoHide() {
    _hide?.cancel();
    if (_pip ||
        _seeking ||
        !widget.controls ||
        !widget.playing ||
        widget.preview ||
        widget.onControlsChanged == null)
      return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted &&
          !MediaQuery.accessibleNavigationOf(context) &&
          ModalRoute.isCurrentOf(context) != false)
        widget.onControlsChanged!(false);
    });
  }

  void _feedback(String message) {
    _hintTimer?.cancel();
    _hint.value = message;
    _hintTimer = Timer(
      const Duration(milliseconds: 720),
      () => _hint.value = null,
    );
    _autoHide();
  }

  void _skip(bool forward) {
    final loc = AppLocalizations.of(context);
    final player = _session.player;
    final state = player.state;
    const skip = NChatVideoController.skip;
    final target = NChatVideoController.seekTarget(
      state.position,
      forward ? skip : -skip,
      state.duration,
    );
    unawaited(player.seek(target));
    _feedback(
      forward ? loc.nvpForward(skip.inSeconds) : loc.nvpRewind(skip.inSeconds),
    );
  }

  void _mute() {
    final vol = _session.player.state.volume;
    if (vol > 0) _savedVolume = vol;
    _volume = vol > 0 ? 0 : _savedVolume;
    unawaited(_session.player.setVolume(_volume));
    _autoHide();
  }

  Widget _edge(bool right, double height) => Expanded(
    flex: 3,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => _skip(right),
      onVerticalDragStart: !_fullscreen
          ? null
          : (_) {
              _volume = _session.player.state.volume;
            },
      onVerticalDragUpdate: !_fullscreen
          ? null
          : (details) {
              final delta = -details.delta.dy / height * 1.5;
              final loc = AppLocalizations.of(context);
              if (right) {
                _volume = (_volume + delta * 100).clamp(0.0, 100.0);
                unawaited(_session.player.setVolume(_volume));
                _feedback('${loc.audioVolume} ${_volume.round()}%');
              } else {
                _brightness = (_brightness + delta).clamp(.01, 1.0);
                unawaited(_viewport.setBrightness(_brightness));
                _feedback(
                  '${loc.nvpBrightness} ${(_brightness * 100).round()}%',
                );
              }
            },
    ),
  );

  @override
  void dispose() {
    _hide?.cancel();
    _hintTimer?.cancel();
    _hint.dispose();
    unawaited(_pipSubscription?.cancel());
    if (_attached) unawaited(_viewport.restoreOnExit());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Stack(
      fit: StackFit.expand,
      children: [
        video.Video(
          controller: session.surface,
          fit: _pip ? BoxFit.contain : _fit,
          controls: null,
          pauseUponEnteringBackgroundMode: false,
          subtitleViewConfiguration: const video.SubtitleViewConfiguration(
            visible: false,
          ),
        ),
        if (!_pip && session.ready) ...[
          LayoutBuilder(
            builder: (_, bounds) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _edge(false, bounds.maxHeight),
                const Spacer(flex: 4),
                _edge(true, bounds.maxHeight),
              ],
            ),
          ),
          if (widget.controls)
            NChatVideoControls(
              session: session,
              preview: widget.preview,
              private: widget.private,
              bottomInset: widget.bottomInset,
              fit: _fit,
              onInteraction: (seeking) {
                _seeking = seeking;
                _autoHide();
              },
              onMute: _mute,
              onFit: () {
                setState(
                  () => _fit = switch (_fit) {
                    BoxFit.contain => BoxFit.cover,
                    BoxFit.cover => BoxFit.scaleDown,
                    _ => BoxFit.contain,
                  },
                );
                _autoHide();
              },
              onPip: _supportsPip ? _enterPip : null,
            ),
          IgnorePointer(
            child: Center(
              child: ValueListenableBuilder<String?>(
                valueListenable: _hint,
                builder: (context, text, _) => text == null
                    ? StreamBuilder<bool>(
                        stream: session.player.stream.buffering,
                        initialData: session.player.state.buffering,
                        builder: (context, snap) =>
                            snap.data == true && widget.playing
                            ? const AppLoading(color: AppTokens.overlayIcon)
                            : const SizedBox.shrink(),
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: NChatTokens.mediaScrim,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Padding(
                          padding: AppSpacing.cardInsetsCompact,
                          child: Text(
                            text,
                            style: AppTypography.bodyStrong.copyWith(
                              color: AppTokens.overlayIcon,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
