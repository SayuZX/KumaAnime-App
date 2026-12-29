import 'dart:io';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'coordinator.dart';

class MediaUploadIndicator extends StatelessWidget {
  const MediaUploadIndicator({
    super.key,
    required this.room,
    required this.item,
    required this.canRetry,
  });
  final PendingText item;
  final String room;
  final bool canRetry;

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
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final palette = context.appColors;
    final delivery = RoomDelivery.instance;
    final retry = item.failed || item.waiting || item.paused;
    final controls = !item.saving && !item.submitting;
    final image =
        item.message.type == MessageType.image ||
        item.message.type == MessageType.gif;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: AppSpacing.touchTarget,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (image)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Image.file(
                        File(item.localPath),
                        width: 32,
                        height: 32,
                        fit: BoxFit.cover,
                        cacheWidth: 112,
                        errorBuilder: (_, _, _) =>
                            const AppIcon(AppIcons.imageNotFound01),
                      ),
                    )
                  else
                    AppIcon(switch (item.message.type) {
                      MessageType.video => AppIcons.video01,
                      MessageType.audio => AppIcons.mic01,
                      _ => AppIcons.file01,
                    }, color: palette.muted),
                  if (!retry)
                    ValueListenableBuilder<double?>(
                      valueListenable: item.progress,
                      builder: (_, value, _) => SizedBox.square(
                        dimension: 44,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          value:
                              value ??
                              (AppAnimations.disabled(context) ? 0 : null),
                          semanticsLabel: _status(l, item.phase.value),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: ValueListenableBuilder<TransferPhase>(
                valueListenable: item.phase,
                builder: (context, phase, _) => Text(
                  _status(l, phase),
                  style: palette.typography.bodySub.copyWith(
                    color: item.failed ? palette.danger : palette.textSub,
                  ),
                ),
              ),
            ),
            if (controls) ...[
              if (retry)
                AppIconButton(
                  icon: item.paused ? AppIcons.play : AppIcons.refresh,
                  tooltip: item.paused ? l.dlResume : l.nxRetry,
                  onPressed: canRetry ? () => delivery.retry(room, item) : null,
                )
              else
                AppIconButton(
                  icon: AppIcons.pause,
                  tooltip: l.dlPause,
                  onPressed: () => delivery.pause(room, item),
                ),
              AppIconButton(
                icon: AppIcons.cancel01,
                tooltip: l.ncCancel,
                onPressed: () => delivery.discard(room, item),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
