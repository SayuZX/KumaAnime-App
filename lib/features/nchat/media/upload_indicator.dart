import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'coordinator.dart';

class MediaUploadIndicator extends StatelessWidget {
  const MediaUploadIndicator({
    super.key,
    required this.room,
    required this.item,
    required this.canRetry,
    this.overlay = false,
  });
  final PendingText item;
  final String room;
  final bool canRetry;
  final bool overlay;

  String _status(AppLocalizations l, TransferPhase phase) {
    if (item.paused) return l.nxPaused;
    if (item.waiting || item.failed) {
      return switch (item.error) {
        'storage' => l.roomStorageFailed,
        'too-large' => l.ncFileTooBig,
        'waiting_keys' || 'recipients_changed' => l.nxWaitingKeys,
        'media_quota' ||
        'media_disk_pressure' ||
        'storage_full' => l.nxDiskBusy,
        'media_integrity' || 'invalid_media' => l.nxCorrupt,
        'media_expired' => l.ncmExpired,
        'slow_mode' || 'message_rate' => l.roomSlowMode,
        'spam_filtered' => l.roomSpam,
        _ => item.failed ? l.nxFailed : l.roomOfflineQueued,
      };
    }
    return switch (phase) {
      TransferPhase.preparing => l.nxPreparing,
      TransferPhase.compressing => l.nxCompressing,
      TransferPhase.encrypting => l.nxEncrypting,
      TransferPhase.queued => l.nxQueued,
      TransferPhase.uploading => l.nxUploading,
      TransferPhase.sent => l.nxSent,
      TransferPhase.downloading => l.nxDownloading,
      TransferPhase.delivered => l.nxDelivered,
      TransferPhase.read => l.nxRead,
      TransferPhase.paused => l.nxPaused,
      TransferPhase.failed => l.nxFailed,
      TransferPhase.cancelled => l.nxCancelled,
      TransferPhase.expired => l.ncmExpired,
    };
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TransferPhase>(
    valueListenable: item.phase,
    builder: (context, phase, _) {
      final l = AppLocalizations.of(context);
      final status = _status(l, phase);
      final retry = item.failed || item.waiting || item.paused;
      final controls = !item.saving && !item.submitting;
      final label = !retry
          ? l.dlPause
          : item.paused
          ? l.dlResume
          : l.nxRetry;
      final icon = !retry
          ? AppIcons.pause
          : item.paused
          ? AppIcons.play
          : AppIcons.refresh;
      void toggle() {
        final delivery = RoomDelivery.instance;
        if (!retry) {
          delivery.pause(room, item);
        } else if (canRetry) {
          delivery.retry(room, item);
        }
      }

      void discard() => RoomDelivery.instance.discard(room, item);
      final color = overlay ? AppTokens.overlayIcon : context.appColors.accent;
      final progress = retry
          ? null
          : ValueListenableBuilder<double?>(
              valueListenable: item.progress,
              builder: (_, value, _) => NChatTransferRing(
                key: ValueKey(phase),
                value: value,
                color: color,
                label: status,
              ),
            );
      final action = AppIconButton(
        icon: icon,
        tooltip: label,
        color: color,
        backgroundColor: overlay ? NChatTokens.mediaScrim : null,
        onPressed: retry && !canRetry ? null : toggle,
      );
      final cancel = AppIconButton(
        icon: AppIcons.cancel01,
        tooltip: l.ncCancel,
        color: overlay ? color : null,
        backgroundColor: overlay ? NChatTokens.mediaScrim : null,
        onPressed: discard,
      );
      if (!overlay) {
        return _row(
          context,
          status,
          progress,
          controls ? [action, cancel] : const [],
        );
      }
      return LayoutBuilder(
        builder: (context, bounds) {
          final compact =
              bounds.maxWidth < AppSpacing.touchTarget * 2 + AppSpacing.sm;
          void options() => AppBottomSheet.show<void>(
            context,
            title: status,
            description: nchatFileNameOf(item.message),
            child: Builder(
              builder: (sheet) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!retry || canRetry)
                    AppSheetOption(
                      label: label,
                      icon: icon,
                      selected: false,
                      onTap: () {
                        Navigator.pop(sheet);
                        if (context.mounted && item.serverId == null) toggle();
                      },
                    ),
                  AppSheetOption(
                    label: l.ncCancel,
                    icon: AppIcons.cancel01,
                    selected: false,
                    onTap: () {
                      Navigator.pop(sheet);
                      if (context.mounted && item.serverId == null) discard();
                    },
                  ),
                ],
              ),
            ),
          );
          final caption = context.appColors.typography.caption;
          final textHeight = MediaQuery.textScalerOf(context)
              .scale(caption.fontSize!);
          final showLabel =
              bounds.maxHeight >=
              AppSpacing.touchTarget +
                  (textHeight * caption.height! + AppSpacing.lg) * 2;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: controls ? options : null,
            onLongPress: controls ? options : null,
            onSecondaryTap: controls ? options : null,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (showLabel)
                  PositionedDirectional(
                    top: AppSpacing.sm,
                    start: AppSpacing.sm,
                    end: AppSpacing.sm,
                    child: Align(
                      alignment: AlignmentDirectional.topStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: NChatTokens.mediaScrim,
                          borderRadius: BorderRadius.circular(
                            NChatTokens.metaChipRadius,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                          child: Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: caption.copyWith(color: color),
                          ),
                        ),
                      ),
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        if (!controls)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: NChatTokens.mediaScrim,
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox.square(
                              dimension: AppSpacing.touchTarget,
                            ),
                          )
                        else if (compact)
                          AppIconButton(
                            icon: retry ? icon : AppIcons.moreHorizontal,
                            tooltip: status,
                            color: color,
                            backgroundColor: NChatTokens.mediaScrim,
                            onPressed: options,
                          )
                        else
                          action,
                        if (progress != null) progress,
                      ],
                    ),
                    if (controls && !compact) ...[
                      const SizedBox(width: AppSpacing.sm),
                      cancel,
                    ],
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );

  Widget _row(
    BuildContext context,
    String status,
    Widget? progress,
    List<Widget> actions,
  ) {
    final palette = context.appColors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: NChatTokens.maxBubbleWidth),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: AppSpacing.touchTarget,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AppIcon(
                    item.message.type == MessageType.audio
                        ? AppIcons.mic01
                        : AppIcons.file01,
                    color: palette.muted,
                  ),
                  if (progress != null) progress,
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                status,
                style: palette.typography.bodySub.copyWith(
                  color: item.failed ? palette.danger : palette.textSub,
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}
