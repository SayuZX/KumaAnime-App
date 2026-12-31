import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/watch_launch.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/player/gestureOverlay.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../browse/discovery_labels.dart';
import 'caption_view.dart';
import 'selectors.dart';
import 'session.dart';

class CatalogControls extends StatefulWidget {
  const CatalogControls(this.session, {super.key});
  final CatalogSession session;
  @override
  State<CatalogControls> createState() => _CatalogControlsState();
}

class _CatalogControlsState extends State<CatalogControls> {
  CatalogSession get session => widget.session;
  NovaPlayerController get ctrl => session.controls;
  int _seekOrigin = 0;
  bool _entering = false;

  Future<void> _pip() async {
    if (_entering) return;
    _entering = true;
    try {
      await session.engine.setPip(!ctrl.snapshot.isPip);
    } on Exception {
      if (mounted) AppNotification.warning(session.strings.nvpPipFailed);
    } finally {
      _entering = false;
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || ctrl.snapshot.isPip)
      return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && ctrl.fullscreen.value) {
      unawaited(ctrl.setFullscreen(false));
      return KeyEventResult.handled;
    }
    if (ctrl.controlsLocked.value) {
      ctrl.showControls();
      return KeyEventResult.ignored;
    }
    switch (key) {
      case LogicalKeyboardKey.mediaPlayPause || LogicalKeyboardKey.space:
        if (session.guest) return KeyEventResult.ignored;
        unawaited(ctrl.togglePlayPause());
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight:
        if (session.guest) return KeyEventResult.ignored;
        unawaited(
          ctrl.seekRelative(
            key == LogicalKeyboardKey.arrowLeft
                ? -ctrl.skipDurationSeconds
                : ctrl.skipDurationSeconds,
          ),
        );
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        unawaited(
          ctrl.updateVolume(
            ctrl.snapshot.volume +
                (key == LogicalKeyboardKey.arrowUp ? .1 : -.1),
          ),
        );
      case LogicalKeyboardKey.keyF || LogicalKeyboardKey.f11:
        unawaited(ctrl.toggleFullscreen());
      case LogicalKeyboardKey.keyM:
        unawaited(ctrl.updateVolume(ctrl.snapshot.volume > 0 ? 0 : 1));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _gestures(bool locked) {
    final settings = currentUserSettings;
    final gestures = settings?.enablePlayerGestures ?? true;
    return GestureOverlay(
      controlsLocked: locked,
      enableHoldToSpeedUp:
          !session.party && (settings?.enableHoldToSpeedUp ?? true),
      enableDoubleTap: !session.guest && (settings?.doubleTapToSkip ?? true),
      enableLevels: gestures,
      enableSeek: !session.guest && gestures,
      onSingleTap: ctrl.toggleControls,
      onDoubleTapLeft: () => ctrl.seekRelative(-ctrl.skipDurationSeconds),
      onDoubleTapRight: () => ctrl.seekRelative(ctrl.skipDurationSeconds),
      onDoubleTapCenter: ctrl.togglePlayPause,
      onSpeedUpStart: ctrl.startSpeedHold,
      onSpeedUpEnd: ctrl.endSpeedHold,
      onSpeedChange: (up) => ctrl.adjustSpeedHold(up ? .25 : -.25),
      getInitialVolume: () async => ctrl.snapshot.volume,
      getInitialBrightness: () =>
          ctrl.orientationService.readBrightness(ctrl.brightness),
      onVolumeUpdate: ctrl.updateVolume,
      onBrightnessUpdate: ctrl.updateBrightness,
      onSeekStart: () {
        _seekOrigin = ctrl.snapshot.position.inMilliseconds;
        ctrl.beginScrub(ctrl.snapshot.position);
      },
      onSeekUpdate: (fraction) {
        final total = ctrl.snapshot.duration.inMilliseconds;
        ctrl.updateScrub(
          Duration(
            milliseconds: (_seekOrigin + fraction * total.clamp(0, 120000))
                .round()
                .clamp(0, total),
          ),
        );
      },
      onSeekEnd: () => ctrl.endScrub(ctrl.timeline.value.displayPosition),
      onSeekCancel: ctrl.cancelScrub,
    );
  }

  Widget _button(Object icon, String label, VoidCallback action) =>
      AppIconButton(
        icon: icon,
        tooltip: label,
        color: AppTokens.overlayIcon,
        onPressed: action,
      );

  Widget _top(PlayerChromeLayout layout) {
    final l = AppLocalizations.of(context);
    final full = ctrl.fullscreen.value;
    final back = _button(
      AppIcons.arrowDown01,
      full ? l.nvpMinimize : l.imGoBack,
      full
          ? () => ctrl.setFullscreen(false)
          : () => Navigator.maybePop(context),
    );
    final next = ctrl.nextEpisode.value;
    if (next.visible) {
      return Row(
        children: [
          back,
          Expanded(
            child: TextButton(
              onPressed: ctrl.playNextEpisode,
              child: Text(
                l.pcNextIn(next.remainingSeconds),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.appColors.typography.bodyStrong.copyWith(
                  color: AppTokens.overlayIcon,
                ),
              ),
            ),
          ),
          _button(
            AppIcons.cancel01,
            l.pcCancel,
            ctrl.cancelNextEpisodeCountdown,
          ),
        ],
      );
    }
    final summary = [
      if (session.item.silentEdition && session.audioTracks.isEmpty) l.silentFilm,
      if (session.unit.season > 0) l.cbSeasonNumber(session.unit.season),
      if (session.unit.number > 0) l.dcEpisodeNumber(session.unit.number),
      ctrl.source.serverLabel,
      ctrl.source.qualityLabel,
    ].where((part) => part.isNotEmpty).join(' · ');
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Row(
      children: [
        back,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  session.item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appColors.typography.bodyStrong.copyWith(
                    color: AppTokens.overlayIcon,
                  ),
                ),
              ),
              if (!large && summary.isNotEmpty)
                Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appColors.typography.caption.copyWith(
                    color: AppTokens.overlayIcon,
                  ),
                ),
            ],
          ),
        ),
        if (!session.party && !session.offlineOnly && layout.width >= 216)
          WatchLaunch(
            title: session.item.title,
            seed: (contentId: session.item.id, unitId: session.unit.id),
            pause: () async {
              await session.engine.pause();
              await ctrl.setFullscreen(false);
            },
          ),
        if (layout.width >= 336 && session.engine.supportsPip)
          _button(AppIcons.pictureInPictureOn, l.pcPip, _pip),
        if (layout.width >= 300)
          _button(AppIcons.lock, l.nvpLock, ctrl.toggleLock),
        _button(
          AppIcons.settings01,
          l.nvpOptions,
          () => session.showMenu(context, PlayerMenu.options),
        ),
      ],
    );
  }

  Widget _bottom(PlayerChromeLayout layout) {
    final l = AppLocalizations.of(context);
    final full = ctrl.fullscreen.value;
    final resize = _button(
      full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
      full ? l.nvpExitScreen : l.nvpScreen,
      ctrl.toggleFullscreen,
    );
    final progress = session.guest
        ? ValueListenableBuilder(
            valueListenable: ctrl.timeline,
            builder: (_, state, _) => Row(
              children: [
                Text(
                  formatNovaTimecode(state.position),
                  style: context.appColors.typography.caption.copyWith(
                    color: AppTokens.overlayIcon,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: LinearProgressIndicator(
                    value: state.progress,
                    semanticsLabel: l.nvpFollowing,
                  ),
                ),
              ],
            ),
          )
        : NovaProgressBar(controller: ctrl);
    if (layout.compact)
      return Row(
        children: [
          if (layout.width >= 240)
            _button(
              AppIcons.closedCaption,
              l.pcSubtitles,
              () => session.showMenu(context, PlayerMenu.subtitles),
            ),
          Expanded(child: progress),
          resize,
        ],
      );
    Widget pill(String label, PlayerMenu menu) => NovaGlassPill(
      label: label,
      onTap: () => session.showMenu(context, menu),
    );
    return Column(
      children: [
        SizedBox(height: AppSpacing.touchTarget, child: progress),
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: AppSpacing.sm,
                    children: [
                      if (session.units.length > 1 || session.hasMoreEpisodes)
                        pill(l.pcEpisodes, PlayerMenu.episodes),
                      pill(l.pcSubtitles, PlayerMenu.subtitles),
                      pill(ctrl.source.qualityLabel, PlayerMenu.quality),
                      if (!session.party)
                        pill('${ctrl.snapshot.speed}×', PlayerMenu.rate),
                      if (session.audioTracks.length > 1)
                        pill(l.pcAudioTracks, PlayerMenu.audio),
                    ],
                  ),
                ),
              ),
              _button(
                AppIcons.fitToScreen,
                l.pcFit,
                () => session.showMenu(context, PlayerMenu.fit),
              ),
              resize,
            ],
          ),
        ),
      ],
    );
  }

  Widget _transport(PlayerChromeLayout layout) {
    if (session.guest)
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ctrl.snapshot.isBuffering)
            const AppLoading(color: AppTokens.overlayIcon),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Padding(
              padding: AppSpacing.cardInsets,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpacing.sm,
                children: [
                  AppIcon(
                    ctrl.snapshot.isPlaying ? AppIcons.play : AppIcons.pause,
                    color: AppTokens.overlayIcon,
                  ),
                  Text(
                    session.strings.nvpFollowing,
                    style: context.appColors.typography.bodyStrong.copyWith(
                      color: AppTokens.overlayIcon,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    return NovaCenterTransport(
      controller: ctrl,
      compact: layout.compact,
      width: layout.width,
    );
  }

  Widget _chrome() => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl,
      ctrl.fullscreen,
      ctrl.controlsVisible,
      ctrl.controlsLocked,
    ]),
    builder: (context, _) {
      final l = AppLocalizations.of(context);
      final locked = ctrl.controlsLocked.value;
      final visible = ctrl.controlsVisible.value;
      return Stack(
        fit: StackFit.expand,
        children: [
          _gestures(locked),
          NovaAnimatedOverlay(
            visible: visible,
            child: locked
                ? SafeArea(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: AppSpacing.cardInsets,
                        child: NovaGlassPill(
                          label: l.pcUnlock,
                          onTap: ctrl.toggleLock,
                          accentFill: true,
                        ),
                      ),
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black87,
                                Colors.black54,
                                Colors.transparent,
                                Colors.black54,
                                Colors.black87,
                              ],
                              stops: [0, .16, .5, .82, 1],
                            ),
                          ),
                        ),
                      ),
                      PlayerChromeFrame(
                        top: (layout) => ValueListenableBuilder(
                          valueListenable: ctrl.nextEpisode,
                          builder: (_, _, _) => _top(layout),
                        ),
                        center: _transport,
                        bottom: _bottom,
                      ),
                    ],
                  ),
          ),
          CaptionLayer(
            session.captions,
            pip: false,
            controlsVisible: visible && !locked,
          ),
          if ((!visible || locked) && ctrl.snapshot.isBuffering)
            IgnorePointer(
              child: Center(
                child: Semantics(
                  label: l.nvpBuffering,
                  child: const AppLoading(color: AppTokens.overlayIcon),
                ),
              ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    if (ctrl.snapshot.isPip) {
      final captions = CaptionLayer(session.captions, pip: true);
      if (Platform.isAndroid) return captions;
      return Stack(
        fit: StackFit.expand,
        children: [
          captions,
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => windowManager.startDragging(),
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: _button(
                AppIcons.maximize01,
                session.strings.nvpExitScreen,
                _pip,
              ),
            ),
          ),
        ],
      );
    }
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Listener(
        onPointerHover: (_) => ctrl.showControls(),
        onPointerDown: (event) => ctrl.pointerDown(event.pointer),
        onPointerUp: (event) => ctrl.pointerUp(event.pointer),
        onPointerCancel: (event) => ctrl.pointerUp(event.pointer),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _chrome(),
            NovaSkipPillOverlay(controller: ctrl),
            SafeArea(child: NovaGestureHud(controller: ctrl)),
          ],
        ),
      ),
    );
  }
}
