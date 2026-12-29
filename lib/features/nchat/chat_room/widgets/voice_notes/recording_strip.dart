import 'dart:async';

import 'package:kumaanime/core/messages/voiceNotePlayer.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart'
    show roomMotion;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'recording_controller.dart';
import 'voice_bubble.dart';
import 'voice_queue.dart';
import 'waveform.dart';

class NChatVoiceRecorder extends StatelessWidget {
  const NChatVoiceRecorder({
    super.key,
    required this.controller,
    required this.enabled,
    required this.unfocus,
  });

  final NChatRecordingController controller;
  final bool enabled;
  final VoidCallback unfocus;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (controller.take != null) {
      return AppIconButton(
        icon: NovaIcons.send,
        tooltip: loc.ncvSend,
        filled: true,
        onPressed: enabled && !controller.busy ? controller.send : null,
      );
    }
    if (controller.active && !controller.holding) {
      return AppIconButton(
        tooltip: loc.ncvPreview,
        icon: AppIcons.tick02,
        filled: true,
        onPressed: enabled && !controller.busy ? controller.finish : null,
      );
    }
    void start(bool hold) {
      if (!enabled || controller.active) return;
      unfocus();
      unawaited(controller.start(hold: hold));
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: controller.holding ? loc.msgVoiceRecording : loc.ncVoiceNote,
      hint: loc.ncvRecordHint,
      child: Listener(
        onPointerCancel: (_) => controller.release(cancelled: true),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: enabled ? (_) => start(true) : null,
          onLongPressMoveUpdate: enabled
              ? (details) => controller.drag(
                  details.offsetFromOrigin,
                  Directionality.of(context),
                )
              : null,
          onLongPressEnd: enabled ? (_) => controller.release() : null,
          onLongPressCancel: enabled
              ? () => controller.release(cancelled: true)
              : null,
          child: Material(
            color: !enabled
                ? context.appColors.layerAlt
                : controller.holding
                ? context.appColors.danger
                : context.appColors.accent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkResponse(
              onTap: enabled && !controller.active ? () => start(false) : null,
              child: SizedBox.square(
                dimension: AppSpacing.touchTarget,
                child: Center(
                  child: AppIcon(
                    controller.cancelArmed ? AppIcons.delete02 : AppIcons.mic01,
                    size: AppIconSize.nav,
                    color: !enabled
                        ? context.appColors.disabled
                        : controller.holding
                        ? context.appColors.scheme.onError
                        : context.appColors.onAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NChatRecordingStrip extends StatelessWidget {
  const NChatRecordingStrip({super.key, required this.controller});
  final NChatRecordingController controller;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final take = controller.take;
    final recorder = controller.recorder;
    if (take != null) return _preview(context, take);
    if (recorder == null) return const SizedBox.shrink();
    final hint = controller.cancelArmed
        ? loc.ncvCancelRelease
        : controller.holding
        ? loc.ncvSlideHint
        : controller.paused
        ? loc.ncvPaused
        : loc.msgVoiceRecording;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (!controller.holding)
              AppIconButton(
                icon: AppIcons.delete02,
                tooltip: loc.ncvDelete,
                color: context.appColors.danger,
                onPressed: controller.discard,
              )
            else
              const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (controller.busy &&
                          roomMotion(context) != Duration.zero)
                        const SizedBox.square(
                          dimension: AppIconSize.sm,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        _RecordPulse(
                          paused: controller.paused || controller.busy,
                        ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            voiceTime(
                              loc,
                              Duration(milliseconds: recorder.elapsedMs),
                            ),
                            style: context.appColors.typography.bodyStrong
                                .copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!controller.busy)
                    RepaintBoundary(
                      child: ValueListenableBuilder<int>(
                        valueListenable: recorder.levels,
                        builder: (_, _, _) => SizedBox(
                          height: AppIconSize.md,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: VoiceWavePainter(
                              samples: recorder.samples,
                              base: context.appColors.strokeStrong,
                              played: controller.paused
                                  ? context.appColors.textSub
                                  : context.appColors.accent,
                              progress: 1,
                              live: true,
                              rtl:
                                  Directionality.of(context) ==
                                  TextDirection.rtl,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (!controller.holding)
              AppIconButton(
                tooltip: controller.paused ? loc.ncvResume : loc.ncvPause,
                icon: controller.paused ? AppIcons.mic01 : AppIcons.pause,
                onPressed: controller.busy ? null : controller.togglePause,
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: AppSpacing.md,
            bottom: AppSpacing.xs,
          ),
          child: Row(
            children: [
              if (controller.holding) ...[
                AppIcon(
                  controller.cancelArmed ? AppIcons.delete02 : AppIcons.lock,
                  size: AppIconSize.inline,
                  color: controller.cancelArmed
                      ? context.appColors.danger
                      : context.appColors.text,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    hint,
                    style: context.appColors.typography.caption.copyWith(
                      color: controller.cancelArmed
                          ? context.appColors.danger
                          : context.appColors.textSub,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _preview(BuildContext context, VoiceNoteTake take) {
    final loc = AppLocalizations.of(context);
    final length = Duration(milliseconds: take.durationMs);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        VoiceTransport(
          owner: controller,
          noteId: take.path,
          samples: take.waveform,
          length: length,
          enabled: !controller.busy,
          foreground: context.appColors.text,
          source: () => VoiceSource(
            owner: controller,
            id: take.path,
            duration: length,
            valid: () => identical(controller.take, take),
            resolve: (_) async => take.path,
            onIssue: (issue) {
              if (context.mounted) voiceIssue(context, issue);
            },
          ),
        ),
        Wrap(
          children: [
            AppIconButton(
              icon: AppIcons.delete02,
              tooltip: loc.ncvDelete,
              color: context.appColors.danger,
              onPressed: controller.busy ? null : controller.discard,
            ),
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: loc.ncvRetake,
              onPressed: controller.busy
                  ? null
                  : () => controller.discard(recordAgain: true),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecordPulse extends StatefulWidget {
  const _RecordPulse({required this.paused});
  final bool paused;

  @override
  State<_RecordPulse> createState() => _RecordPulseState();
}

class _RecordPulseState extends State<_RecordPulse>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    lowerBound: .45,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_RecordPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.paused || roomMotion(context) == Duration.zero) {
      _pulse.stop();
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true, period: NChatTokens.slow * 2);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _pulse,
    child: Container(
      width: AppSpacing.itemLoose,
      height: AppSpacing.itemLoose,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.paused
            ? context.appColors.textSub
            : context.appColors.danger,
      ),
    ),
  );
}
