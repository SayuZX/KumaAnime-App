import 'dart:async';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

final _requests = <NChatDownload>{};

Future<void> requestMediaResend(BuildContext context, NChatDownload task) async {
  if (task.message.extras['viewOnce'] == true ||
      !task.expired || task.uid != downloadOwner(task.room)) return;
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
  } on Exception catch (error) {
    if (context.mounted && task.uid == downloadOwner(task.room)) {
      AppNotification.error(novaErrorText(l, error, fallback: l.nstoreRecoverFailed));
    }
  } finally {
    _requests.remove(task);
  }
}

class NChatTransferRing extends StatelessWidget {
  const NChatTransferRing({
    super.key,
    required this.value,
    required this.color,
    required this.label,
  });

  final double? value;
  final Color color;
  final String label;
  static final _percent = <String, NumberFormat>{};

  @override
  Widget build(BuildContext context) {
    final reduced = NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context);
    final target = value?.clamp(0.0, 1.0);
    Widget ring(double? progress) => CircularProgressIndicator(
      value: progress,
      color: color,
      backgroundColor: color.withValues(alpha: .25),
      strokeWidth: AppSpacing.xs / 2,
    );
    final locale = AppLocalizations.of(context).localeName;
    final percent = target == null
        ? null
        : (_percent[locale] ??= NumberFormat.percentPattern(locale)).format(target);
    return IgnorePointer(
      child: Semantics(
        label: label,
        value: percent,
        excludeSemantics: true,
        child: SizedBox.square(
          dimension: AppSpacing.touchTarget - AppSpacing.xs,
          child: reduced
              ? ring(target ?? 0)
              : target == null
              ? ring(null)
              : TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: target),
                  duration: NChatTokens.fast,
                  curve: AppAnimations.curve,
                  builder: (_, progress, _) => ring(progress),
                ),
        ),
      ),
    );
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
    this.listen = true,
  });

  final NChatDownload task;
  final VoidCallback? onReady;
  final VoidCallback? onStart;
  final Object readyIcon;
  final String? readyLabel;
  final bool overlay;
  final bool listen;

  @override
  Widget build(BuildContext context) => listen
      ? ListenableBuilder(listenable: task, builder: (context, _) => _button(context))
      : _button(context);

  Widget _button(BuildContext context) {
    if (task.message.extras['viewOnce'] == true) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final ready = task.file != null;
    final expired = !ready && task.expired;
    final running = !ready && task.running;
    if (ready && onReady == null) return const SizedBox.shrink();
    if (expired && task.uid == task.message.senderId) {
      return AppIcon(
        AppIcons.alertCircle,
        semanticLabel: l.ncmExpired,
        color: overlay ? AppTokens.overlayIcon : context.appColors.textSub,
      );
    }
    void start() => unawaited(task.start());
    final (icon, label, action) = switch ((ready, expired, running, task.paused, task.failed)) {
      (true, _, _, _, _) => (readyIcon, readyLabel ?? l.ncOpen, onReady),
      (_, true, _, _, _) => (
        AppIcons.repeat,
        '${l.ncmExpired} · ${l.ncmRequestResend}',
        () => requestMediaResend(context, task),
      ),
      (_, _, true, _, _) => (AppIcons.pause, l.ncmPause, task.pause),
      (_, _, _, true, _) => (AppIcons.play, l.ncmResume, onStart ?? start),
      (_, _, _, _, true) => (AppIcons.repeat, l.retry, onStart ?? start),
      _ => (AppIcons.download04, l.ncmDownload, onStart ?? start),
    };
    final color = overlay ? AppTokens.overlayIcon : context.appColors.accent;
    final button = AppIconButton(
      icon: icon,
      tooltip: label,
      tonal: true,
      color: color,
      backgroundColor: overlay ? NChatTokens.mediaScrim : null,
      onPressed: action,
    );
    if (!running) return button;
    return Stack(
      alignment: Alignment.center,
      children: [
        button,
        NChatTransferRing(value: task.progress, color: color, label: l.ncmDownloading),
      ],
    );
  }
}

class NChatViewerTransfer extends StatelessWidget {
  const NChatViewerTransfer({super.key, required this.task, required this.onStart});
  final NChatDownload task;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: task,
    builder: (context, _) {
      if (task.message.extras['viewOnce'] == true) return const SizedBox.shrink();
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
                style: TextButton.styleFrom(foregroundColor: AppTokens.overlayIcon, backgroundColor: NChatTokens.mediaScrim),
                icon: const AppIcon(AppIcons.repeat),
                label: Text('${l.ncmExpired}\n${l.ncmRequestResend}', textAlign: TextAlign.center),
                onPressed: () => requestMediaResend(context, task),
              )
            else ...[
              NChatTransferControl(task: task, overlay: true, onStart: onStart, listen: false),
              if (task.running || task.paused)
                AppIconButton(
                  icon: AppIcons.cancel01,
                  color: AppTokens.overlayIcon,
                  backgroundColor: NChatTokens.mediaScrim,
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
