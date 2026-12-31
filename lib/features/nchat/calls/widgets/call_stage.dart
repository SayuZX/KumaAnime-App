import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/calls/session/call_controller.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

class CallStage extends StatefulWidget {
  const CallStage(
    this.call, {
    super.key,
    required this.pip,
    required this.controls,
  });
  final CallController call;
  final bool pip;
  final bool controls;

  @override
  State<CallStage> createState() => _CallStageState();
}

class _CallStageState extends State<CallStage> {
  bool _swapped = false;
  final _position = ValueNotifier<Offset?>(null);
  CallController get call => widget.call;

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  Widget _feed(bool local) {
    final shared = local ? call.sharing : call.remoteSharing;
    return RepaintBoundary(
      child: RTCVideoView(
        local ? call.localRenderer : call.remoteRenderer,
        key: ValueKey(local),
        mirror: local && call.frontCamera && call.mirror && !shared,
        objectFit: shared
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final hasVideo = call.ready && call.video;
    final remote = hasVideo && call.remoteVideoOn;
    final local =
        hasVideo &&
        !widget.pip &&
        (call.sharing ? !call.sharePaused : !call.cameraOff);
    final canSwap = remote && !call.sharing;
    final swapped = canSwap && local && _swapped;
    final showPreview = local && (remote || call.phase != CallPhase.ringing);
    final showLocal = swapped || (local && !showPreview);
    final showFeed = remote || showLocal;
    final lite = NChatPerformance.watch(context) == NChatTier.lite;
    final reduced = lite || NChatTokens.reduceMotion ||
        MediaQuery.disableAnimationsOf(context) || AppAnimations.disabled(context);
    final preview = showPreview ? _feed(!swapped) : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (showFeed)
          _feed(showLocal)
        else
          _Identity(call, compact: widget.pip),
        if (showPreview)
          SafeArea(
            child: AnimatedPadding(
              duration: reduced ? Duration.zero : NChatTokens.fast,
              padding: EdgeInsets.fromLTRB(
                12,
                widget.controls ? 96 : 12,
                12,
                widget.controls && MediaQuery.sizeOf(context).width < 380
                    ? 152
                    : widget.controls
                    ? 100
                    : 12,
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final width = math.min(
                    126.0,
                    math.min(box.maxWidth * .31, box.maxHeight * .72),
                  );
                  if (width < 44) return const SizedBox.shrink();
                  final height = width * 4 / 3;
                  final maxX = box.maxWidth - width;
                  final maxY = box.maxHeight - height;
                  final rtl = Directionality.of(context) == TextDirection.rtl;
                  Offset clamp(Offset? p) => Offset(
                    (p?.dx ?? (rtl ? 0.0 : maxX)).clamp(0.0, maxX).toDouble(),
                    (p?.dy ?? 0.0).clamp(0.0, maxY).toDouble(),
                  );
                  void snap() {
                    final position = clamp(_position.value);
                    _position.value = Offset(
                      position.dx > maxX / 2 ? maxX : 0,
                      position.dy > maxY / 2 ? maxY : 0,
                    );
                  }
                  void move() {
                    final position = clamp(_position.value);
                    _position.value = Offset(
                      position.dx > maxX / 2 ? 0 : maxX,
                      position.dy,
                    );
                  }
                  return ValueListenableBuilder<Offset?>(
                    valueListenable: _position,
                    builder: (_, offset, child) {
                      final position = clamp(offset);
                      return Stack(children: [
                        Positioned(
                          left: position.dx,
                          top: position.dy,
                          width: width,
                          height: height,
                          child: child!,
                        ),
                      ]);
                    },
                    child: Semantics(
                          button: true,
                          label: canSwap ? loc.directSwap : loc.directMove,
                          onLongPress: move,
                          child: GestureDetector(
                            onPanUpdate: (event) => _position.value =
                                clamp(clamp(_position.value) + event.delta),
                            onPanEnd: (_) => snap(),
                            onPanCancel: snap,
                            onLongPress: move,
                            onTap: canSwap
                                ? () => setState(() => _swapped = !_swapped)
                                : move,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.lg,
                                ),
                                border: Border.all(
                                  color: context.appColors.strokeStrong,
                                ),
                                boxShadow: lite ? null : AppTokens.shadow(2),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.lg,
                                ),
                                child: preview,
                              ),
                            ),
                          ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _Identity extends StatelessWidget {
  const _Identity(this.call, {required this.compact});
  final CallController call;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final name = call.lease.title;
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final small = compact || box.maxHeight < 420;
          final size = math.min(small ? 56.0 : 112.0, box.maxHeight * .20);
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!compact &&
                      call.video &&
                      call.ready &&
                      call.phase == CallPhase.ongoing)
                    AppIcon(AppIcons.videoOff, color: palette.textSub),
                  CallPortrait(call, size: size),
                  if (!compact &&
                      call.phase == CallPhase.ongoing &&
                      call.stats.speaking &&
                      !call.remoteMuted)
                    Semantics(
                      label: loc.grSpeaking,
                      child: AppIcon(
                        AppIcons.audioWave01,
                        color: palette.success,
                      ),
                    ),
                  SizedBox(height: small ? AppSpacing.sm : AppSpacing.xxl),
                  NovaNameplate(
                    uid: call.peer['uid'],
                    child: Text(
                      name.isEmpty ? loc.ncCall : name,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: small
                          ? palette.typography.bodyStrong
                          : palette.typography.display,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  DefaultTextStyle(
                    style: palette.typography.bodySub.copyWith(
                      color: palette.textSub,
                    ),
                    child: CallStatusText(call.lease, reason: call.endReason),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
