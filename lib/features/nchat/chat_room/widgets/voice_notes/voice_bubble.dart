import 'dart:async';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/audio/voice_note_output.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/voiceNotePlayer.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart'
    show NChatLook;
import 'package:kumaanime/ui/pages/messages/messageWidgets/replyContentLayout.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_queue.dart';
import 'waveform.dart';

class NChatVoiceNoteBubble extends StatefulWidget {
  const NChatVoiceNoteBubble({
    super.key,
    required this.message,
    required this.conversationId,
    required this.mine,
    this.enabled = true,
    this.metadata,
  });

  final ChatMessage message;
  final String conversationId;
  final bool mine;
  final bool enabled;
  final Widget? metadata;

  @override
  State<NChatVoiceNoteBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<NChatVoiceNoteBubble> {
  late List<int> _bars = nchatWaveformOf(widget.message);

  @override
  void didUpdateWidget(NChatVoiceNoteBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.message, widget.message))
      _bars = nchatWaveformOf(widget.message);
    if (oldWidget.conversationId != widget.conversationId ||
        oldWidget.message.id != widget.message.id ||
        widget.message.deleted ||
        oldWidget.message.mediaUrl != widget.message.mediaUrl)
      _stopStandalone();
  }

  void _stopStandalone() {
    final player = VoiceNotePlayer.instance;
    if (player.owns(this)) unawaited(player.stop());
  }

  @override
  void dispose() {
    _stopStandalone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final queue = NChatVoiceQueue.of(context);
    final message = widget.message;
    final room = widget.conversationId;
    final task = widget.enabled && room.isNotEmpty && message.mediaUrl.isNotEmpty && !message.deleted && !message.isExpired
        ? NChatDownloads.instance.task(room, message)
        : null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppSpacing.touchTarget * 6),
      child: VoiceTransport(
        owner: queue ?? this,
        noteId: message.id,
        transfer: task,
        samples: _bars,
        length: Duration(seconds: nchatDurationOf(message)),
        foreground: widget.metadata == null
            ? context.appColors.text
            : NChatLook.of(context).bubble(widget.mine).text,
        metadata: widget.metadata,
        enabled:
            widget.enabled &&
            !message.deleted &&
            !message.isExpired &&
            message.mediaUrl.isNotEmpty,
        source: () =>
            queue?.source(message) ??
            messageSource(
              owner: this,
              room: room,
              message: message,
              valid: () =>
                  mounted &&
                  widget.message.id == message.id &&
                  widget.conversationId == room,
              onIssue: (issue) {
                if (mounted) voiceIssue(context, issue);
              },
            ),
      ),
    );
  }
}

class VoiceTransport extends StatelessWidget {
  const VoiceTransport({
    super.key,
    required this.owner,
    required this.noteId,
    required this.samples,
    required this.length,
    required this.foreground,
    required this.source,
    this.transfer,
    this.metadata,
    this.enabled = true,
  });

  final Object owner;
  final String noteId;
  final List<int> samples;
  final Duration length;
  final Color foreground;
  final VoiceSource Function() source;
  final NChatDownload? transfer;
  final Widget? metadata;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final player = VoiceNotePlayer.instance;
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: transfer == null ? player : Listenable.merge([player, transfer]),
      builder: (context, _) {
        final current = player.owns(owner, noteId);
        final task = transfer;
        final remote = task != null && task.file == null && !task.message.isHiddenFor(task.uid);
        final incoming = task != null && task.uid.isNotEmpty && task.uid != task.message.senderId &&
            mediaCategory(task.message) == CacheCategory.voice;
        final playing = current && player.playing;
        final unheard = !playing && incoming && VoiceListens.unplayed(task.uid, task.room, noteId);
        final loading = current && player.loading;
        final reduced =
            MediaQuery.disableAnimationsOf(context) ||
            NChatLook.of(context).animationIntensity == 0;
        final duration = current && player.duration > Duration.zero
            ? player.duration
            : length;
        final rate = NumberFormat('0.#', loc.localeName).format(player.speed);
        final play = AppIconButton(
          icon: playing
              ? AppIcons.pause
              : loading
              ? AppIcons.cancel01
              : AppIcons.play,
          tooltip: playing
              ? loc.ncvPausePlay
              : loading
              ? loc.ncCancel
              : loc.ncvPlay,
          size: AppSpacing.buttonCompact,
          filled: true,
          onPressed: enabled ? () => player.toggle(source()) : null,
        );
        final action = remote && !playing && (task.running || task.expired || task.paused || task.failed)
            ? NChatTransferControl(task: task, onStart: () => player.toggle(source()))
            : loading && !reduced
            ? Stack(
                alignment: Alignment.center,
                children: [
                  play,
                  const IgnorePointer(
                    child: SizedBox.square(
                      dimension: AppSpacing.buttonHeight,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ],
              )
            : play;
        final speed = SizedBox.square(
          dimension: AppSpacing.touchTarget,
          child: Tooltip(
            message: loc.ncvSpeed(rate),
            child: TextButton(
              onPressed: enabled ? player.cycleSpeed : null,
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  loc.ncvRate(rate),
                  style: AppTypography.caption.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        );
        final route = current && VoiceNoteOutput.supported
            ? AppIconButton(
                tooltip: loc.ncvRoute,
                icon: switch (player.output) {
                  VoiceOutput.automatic => AppIcons.headphones,
                  VoiceOutput.speaker => AppIcons.speaker,
                  VoiceOutput.earpiece => AppIcons.call,
                  VoiceOutput.bluetooth => AppIcons.bluetooth,
                },
                iconSize: AppIconSize.inline,
                color: foreground,
                onPressed: enabled && !loading ? () => _output(context) : null,
              )
            : null;
        Widget timeline(Duration position, bool compact) {
          final stamp = current && position > Duration.zero
              ? '${voiceTime(loc, position)} / ${voiceTime(loc, duration)}'
              : voiceTime(loc, duration);
          final time = Wrap(
            spacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (unheard) Semantics(
                label: loc.ncvUnplayed,
                child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: foreground),
                  child: const SizedBox.square(dimension: AppSpacing.sm)),
              ),
              Text(stamp, textWidthBasis: TextWidthBasis.longestLine,
                style: AppTypography.caption.copyWith(color: foreground, fontFeatures: const [FontFeature.tabularFigures()])),
              if (remote && task.expired) Text(loc.ncmExpired, style: AppTypography.caption.copyWith(color: foreground)),
            ],
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  action,
                  Expanded(
                    child: VoiceWaveform(
                      samples: samples,
                      foreground: foreground,
                      position: position,
                      duration: duration,
                      onSeek: enabled && !loading && !(remote && task.expired)
                          ? (value) => player.seek(source(), value)
                          : null,
                      animate: playing,
                    ),
                  ),
                  if (remote && (task.running || task.paused))
                    AppIconButton(
                      tooltip: loc.ncCancel,
                      icon: AppIcons.cancel01,
                      color: foreground,
                      onPressed: () {
                        if (loading) unawaited(player.stop());
                        task.cancel();
                      },
                    )
                  else
                    speed,
                  if (!compact && route != null) route,
                ],
              ),
              Row(
                children: [
                  if (compact && route != null)
                    route
                  else
                    SizedBox(
                      width: AppSpacing.touchTarget,
                      height: compact && VoiceNoteOutput.supported
                          ? AppSpacing.touchTarget
                          : null,
                    ),
                  Expanded(
                    child: metadata == null
                        ? time
                        : ReplyContentLayout(body: time, metadata: metadata!),
                  ),
                ],
              ),
            ],
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < AppSpacing.touchTarget * 4;
            if (!current) return timeline(Duration.zero, compact);
            return ValueListenableBuilder<Duration>(
              valueListenable: player.position,
              builder: (_, position, _) => timeline(position, compact),
            );
          },
        );
      },
    );
  }

  Future<void> _output(BuildContext context) async {
    final player = VoiceNotePlayer.instance;
    final loc = AppLocalizations.of(context);
    try {
      final available = await VoiceNoteOutput.available();
      if (!context.mounted || !player.owns(owner, noteId)) return;
      final selected = await AppBottomSheet.choose<VoiceOutput>(
        context,
        title: loc.ncvRoute,
        choices: {
          for (final route in available)
            route: switch (route) {
              VoiceOutput.automatic => loc.ncvAutomatic,
              VoiceOutput.speaker => loc.ncvSpeaker,
              VoiceOutput.earpiece => loc.ncvEarpiece,
              VoiceOutput.bluetooth => loc.ncvBluetooth,
            },
        },
        selected: player.output,
      );
      if (!context.mounted || selected == null || !player.owns(owner, noteId))
        return;
      if (selected == VoiceOutput.bluetooth &&
          !await VoiceNoteOutput.allowBluetooth()) {
        if (context.mounted) voiceIssue(context, VoiceIssue.output);
        return;
      }
      if (context.mounted && player.owns(owner, noteId))
        await player.selectOutput(selected);
    } on Exception {
      if (context.mounted) voiceIssue(context, VoiceIssue.output);
    }
  }
}
