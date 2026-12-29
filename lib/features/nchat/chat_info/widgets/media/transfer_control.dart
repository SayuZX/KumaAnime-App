import 'dart:async';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

final _requests = <NChatDownload>{};

Future<void> requestMediaResend(BuildContext context, NChatDownload task) async {
  if (!task.expired || task.uid != downloadOwner(task.room)) return;
  final l = AppLocalizations.of(context);
  if (task.uid == task.message.senderId) {
    AppNotification.warning(l.ncmExpired);
    return;
  }
  if (!_requests.add(task)) return;
  try {
    await task.requestResend();
    if (context.mounted && task.uid == downloadOwner(task.room)) {
      AppNotification.success(l.ncmResendRequested);
    }
  } on Exception {
    if (context.mounted && task.uid == downloadOwner(task.room)) {
      AppNotification.error(l.ncActionFailed);
    }
  } finally {
    _requests.remove(task);
  }
}

/// A paused transfer retains its verified chunks. Cancelling is separate so a
/// second tap on the circular control always resumes rather than discards.
class NChatTransferControl extends StatelessWidget {
  const NChatTransferControl({
    super.key,
    required this.task,
    this.onReady,
    this.readyIcon = AppIcons.cloudSavingDone01,
    this.readyLabel,
    this.overlay = false,
    this.onStart,
  });

  final NChatDownload task;
  final VoidCallback? onReady;
  final VoidCallback? onStart;
  final Object readyIcon;
  final String? readyLabel;
  final bool overlay;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: task,
    builder: (context, _) {
      final l = AppLocalizations.of(context);
      final ready = task.file != null;
      final expired = !ready && task.expired;
      final running = !ready && task.running;
      if (ready && onReady == null) return const SizedBox.shrink();
      if (expired && task.uid == task.message.senderId) {
        return AppIcon(AppIcons.alertCircle, semanticLabel: l.ncmExpired,
            color: overlay ? AppTokens.overlayIcon : context.appColors.textSub);
      }
      void start() => unawaited(task.start());
      final (icon, label, action) = switch ((ready, expired, running, task.paused, task.failed)) {
        (true, _, _, _, _) => (readyIcon, readyLabel ?? l.ncOpen, onReady),
        (_, true, _, _, _) => (AppIcons.repeat, '${l.ncmExpired} · ${l.ncmRequestResend}', () => requestMediaResend(context, task)),
        (_, _, true, _, _) => (AppIcons.pause, l.ncmPause, task.pause),
        (_, _, _, true, _) => (AppIcons.play, l.ncmResume, onStart ?? start),
        (_, _, _, _, true) => (AppIcons.repeat, l.retry, onStart ?? start),
        _ => (AppIcons.download04, l.ncmDownload, onStart ?? start),
      };
      final color = overlay ? AppTokens.overlayIcon : context.appColors.accent;
      final reduced = NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
      return Stack(
        alignment: Alignment.center,
        children: [
          AppIconButton(
            icon: icon,
            tooltip: label,
            tonal: true,
            color: color,
            backgroundColor: overlay ? Colors.black.withValues(alpha: .75) : null,
            onPressed: action,
          ),
          if (running)
            IgnorePointer(
              child: SizedBox.square(
                dimension: AppSpacing.touchTarget - AppSpacing.xs,
                child: CircularProgressIndicator(
                  value: task.progress ?? (reduced ? 0 : null),
                  color: color,
                  backgroundColor: color.withValues(alpha: .25),
                  strokeWidth: 2,
                  semanticsLabel: l.ncmDownloading,
                ),
              ),
            ),
        ],
      );
    },
  );
}

class NChatViewerTransfer extends StatelessWidget {
  const NChatViewerTransfer({super.key, required this.task, required this.onStart});
  final NChatDownload task;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: task,
    builder: (context, _) {
      final l = AppLocalizations.of(context);
      return Center(
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (task.expired && task.uid == task.message.senderId)
              Text(l.ncmExpired, style: const TextStyle(color: AppTokens.overlayIcon))
            else if (task.expired)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppTokens.overlayIcon, backgroundColor: Colors.black.withValues(alpha: .75)),
                icon: const AppIcon(AppIcons.repeat),
                label: Text('${l.ncmExpired}\n${l.ncmRequestResend}', textAlign: TextAlign.center),
                onPressed: () => requestMediaResend(context, task),
              )
            else ...[
              NChatTransferControl(task: task, overlay: true, onStart: onStart),
              if (task.running || task.paused)
                AppIconButton(
                  icon: AppIcons.cancel01,
                  color: AppTokens.overlayIcon,
                  backgroundColor: Colors.black.withValues(alpha: .75),
                  tooltip: l.ncCancel,
                  onPressed: task.cancel,
                ),
            ],
          ],
        ),
      );
    },
  );
}
