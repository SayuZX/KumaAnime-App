import 'dart:async';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/transfer_control.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

/// Only the transfer controls listen for byte progress; the album and captions
/// stay put. A movie's primary tap opens the viewer, even before downloading.
class NChatMediaProgress extends StatelessWidget {
  const NChatMediaProgress({
    super.key,
    required this.size,
    required this.details,
    this.task,
    this.play,
  });

  final Size size;
  final String details;
  final NChatDownload? task;
  final VoidCallback? play;

  static const _target = AppSpacing.touchTarget;
  static const _pair = _target * 2 + AppSpacing.sm;

  @override
  Widget build(BuildContext context) {
    final download = task;
    if (download == null) return _overlay(context, null);
    if (download.message.extras['viewOnce'] == true)
      return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: download,
      builder: (context, _) =>
          _overlay(context, download.file == null ? download : null),
    );
  }

  Widget _overlay(BuildContext context, NChatDownload? transfer) {
    final l = AppLocalizations.of(context);
    final expired = transfer?.expired == true;
    final label = expired ? l.ncmExpired : details;
    final active = transfer != null && (transfer.running || transfer.paused);
    final wide = size.width >= _pair;
    final tall = size.height >= _pair + _target;
    final roomBesidePlay = size.width >= _target * 3 + AppSpacing.sm * 2;
    final flank = play != null && !expired && roomBesidePlay;
    final showPlay =
        flank ||
        play != null && !active && !expired && transfer?.failed != true;
    Widget cancel(NChatDownload download) => AppIconButton(
      icon: AppIcons.cancel01,
      tooltip: l.ncCancel,
      color: AppTokens.overlayIcon,
      backgroundColor: NChatTokens.mediaScrim,
      onPressed: download.cancel,
    );

    Widget controls(NChatDownload download) {
      if (active && !wide && !tall) {
        return Stack(
          alignment: Alignment.center,
          children: [
            AppIconButton(
              icon: AppIcons.moreHorizontal,
              tooltip: download.paused ? l.ncmPaused : l.ncmDownloading,
              color: AppTokens.overlayIcon,
              backgroundColor: NChatTokens.mediaScrim,
              onPressed: () => _options(context, download),
            ),
            if (download.running)
              NChatTransferRing(
                value: download.progress,
                color: AppTokens.overlayIcon,
                label: l.ncmDownloading,
              ),
          ],
        );
      }
      final control = NChatTransferControl(
        task: download,
        overlay: true,
        listen: false,
      );
      if (!active) return control;
      return Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        spacing: AppSpacing.sm,
        mainAxisSize: MainAxisSize.min,
        children: [control, cancel(download)],
      );
    }

    final controlHeight = active && !wide && tall ? _pair : _target;
    return Stack(
      alignment: Alignment.center,
      children: [
        if (label.isNotEmpty && size.height >= controlHeight + _target)
          PositionedDirectional(
            start: AppSpacing.itemTight,
            top: AppSpacing.itemTight,
            end: AppSpacing.itemTight,
            height: (size.height - controlHeight) / 2 - AppSpacing.itemTight,
            child: IgnorePointer(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: NChatMediaLabel(label),
                ),
              ),
            ),
          ),
        if (showPlay)
          AppIconButton(
            icon: AppIcons.play,
            iconSize: AppIconSize.lg,
            tooltip: l.ncmPlay,
            color: AppTokens.overlayIcon,
            backgroundColor: NChatTokens.mediaScrim,
            onPressed: play,
          ),
        if (transfer != null && !showPlay)
          controls(transfer)
        else if (transfer != null && flank) ...[
          PositionedDirectional(
            end: AppSpacing.sm,
            child: NChatTransferControl(
              task: transfer,
              overlay: true,
              listen: false,
            ),
          ),
          if (active)
            PositionedDirectional(
              start: AppSpacing.sm,
              child: cancel(transfer),
            ),
        ],
      ],
    );
  }

  void _options(BuildContext context, NChatDownload download) {
    final l = AppLocalizations.of(context);
    AppBottomSheet.show<void>(
      context,
      title: download.paused ? l.ncmPaused : l.ncmDownloading,
      child: Builder(
        builder: (sheet) => ListenableBuilder(
          listenable: download,
          builder: (_, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (download.running || download.paused) ...[
                AppSheetOption(
                  label: download.paused ? l.ncmResume : l.ncmPause,
                  icon: download.paused ? AppIcons.play : AppIcons.pause,
                  selected: false,
                  onTap: () {
                    Navigator.pop(sheet);
                    if (download.running) {
                      download.pause();
                    } else if (download.paused) {
                      unawaited(download.start());
                    }
                  },
                ),
                AppSheetOption(
                  label: l.ncCancel,
                  icon: AppIcons.cancel01,
                  selected: false,
                  onTap: () {
                    Navigator.pop(sheet);
                    if (download.running || download.paused) download.cancel();
                  },
                ),
              ] else
                AppSheetOption(
                  label: MaterialLocalizations.of(context).closeButtonLabel,
                  icon: AppIcons.cancel01,
                  selected: false,
                  onTap: () => Navigator.pop(sheet),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NChatMediaLabel extends StatelessWidget {
  const NChatMediaLabel(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: NChatTokens.mediaScrim,
      borderRadius: BorderRadius.circular(NChatTokens.metaChipRadius),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.appColors.typography.caption.copyWith(
          color: AppTokens.overlayIcon,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}
