part of 'library.dart';

class _DownloadRow extends StatelessWidget {
  const _DownloadRow({super.key, required this.queue, required this.entry});
  final DownloadQueue queue;
  final DownloadEntry entry;

  Future<void> _open(BuildContext context) async {
    final item = entry.item;
    if (queue != ContentDownloads.instance.queue) return;
    final now = DateTime.now();
    final unit = entry.unit;
    if (!entry.saved || entry.expired(now)) {
      AppNotification.error(AppLocalizations.of(context).offlineRemoved);
      return;
    }
    final units = selectUnits([
      for (final e in queue.entries)
        if (e.saved && e.item.id == item.id && !e.expired(now)) e.unit,
    ]);
    final page = item.readable
        ? NovaReaderPage(item: item, unit: unit, units: units)
        : NovaPlaybackPage(item: item, unit: unit, units: units);
    await openBrowsePage(context, page);
  }

  void _credits(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final unit = entry.unit;
    final url = unit.url.isNotEmpty ? unit.url : entry.item.url;
    AppBottomSheet.show<void>(
      context,
      title: loc.offlineCredits,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.item.title, style: AppTypography.subtitle),
          const SizedBox(height: AppSpacing.sm),
          for (final license in {
            unit.license,
            for (final row in entry.credits) ContentSource.fromMap(row).license,
          }.where((s) => s.isNotEmpty))
            SelectableText(license, style: AppTypography.body),
          if (url.isNotEmpty)
            TextButton(
              onPressed: () => openSource(context, url),
              child: Text(loc.cbSource),
            ),
          for (final row in entry.credits.skip(1))
            if (row['creditUrl'] case final String link when link.isNotEmpty)
              TextButton(
                onPressed: () => openSource(context, link),
                child: Text(
                  '${loc.pcSubtitles} · ${row['label'] ?? row['language']}',
                ),
              ),
        ],
      ),
    );
  }

  String _status(AppLocalizations loc) => switch (entry.state) {
    DownloadState.queued => switch (queue.waiting) {
      DownloadWait.foreground => loc.offlineWaitForeground,
      DownloadWait.wifi => loc.offlineWaitWifi,
      null => loc.offlineQueued,
    },
    DownloadState.running => loc.offlineRunning,
    DownloadState.paused => loc.offlinePaused,
    DownloadState.removing => loc.offlineRemoving,
    DownloadState.saved => loc.dlCompleted,
    DownloadState.failed => switch (entry.problem) {
      DownloadProblem.rights => loc.offlineRights,
      DownloadProblem.expired => loc.offlineRemoved,
      DownloadProblem.storage => loc.offlineStorage,
      DownloadProblem.space => loc.offlineSpace,
      DownloadProblem.quality => loc.offlineQualityUnavailable,
      DownloadProblem.invalid => loc.offlineInvalid,
      _ => loc.offlineUnavailable,
    },
  };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final item = entry.item;
    final unit = entry.unit;
    final label = loc.unitTitle(unit, item.readable);
    final details = [
      if (unit.season > 0) loc.cbSeasonNumber(unit.season),
      if (item.kind != ContentKind.movie) label,
      if (unit.title.isNotEmpty &&
          unit.title != label &&
          unit.title != item.title)
        unit.title,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: RepaintBoundary(
        child: ListenableBuilder(
          listenable: entry,
          builder: (context, _) {
            final failed = entry.state == DownloadState.failed;
            final active = entry.state == DownloadState.running;
            final seconds = entry.seconds;
            final speed = entry.rate;
            final progress = entry.progress;
            final saved = entry.saved;
            final status = _status(loc);
            final information = [
              if (entry.height case final int height when height > 0)
                '${height}p',
              if (entry.bytes > 0)
                active && entry.total > 0
                    ? '${formatTraffic(context, entry.bytes)} / ${formatTraffic(context, entry.total)}'
                    : formatTraffic(context, entry.bytes),
              if (active && speed != null && speed > 0)
                loc.offlineRate(formatTraffic(context, speed)),
              if (active && seconds != null)
                seconds < 60
                    ? loc.dlEta(seconds)
                    : loc.offlineMinutes((seconds / 60).ceil()),
            ];
            return NovaCard(
              variant: NovaCardVariant.media,
              onTap: saved ? () => _open(context) : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.title, style: AppTypography.bodyStrong),
                            if (details.isNotEmpty)
                              Text(details, style: AppTypography.bodySub),
                          ],
                        ),
                      ),
                      if (saved)
                        AppIconButton(
                          icon: item.readable
                              ? AppIcons.bookmark01
                              : AppIcons.play,
                          tooltip: loc.dlOpen,
                          tonal: true,
                          onPressed: () => _open(context),
                        ),
                    ],
                  ),
                  if (active ||
                      entry.state == DownloadState.paused ||
                      entry.state == DownloadState.queued)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: _DownloadProgress(
                        value: progress,
                        active: active,
                        label: status,
                      ),
                    ),
                  if (information.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        information.join(' · '),
                        style: AppTypography.caption,
                      ),
                    ),
                  if (saved && entry.expiresAt != null)
                    Text(
                      loc.offlineExpires(loc.dateTime(entry.expiresAt!)),
                      style: AppTypography.bodySub,
                    ),
                  if (saved && entry.sizes.contains(0))
                    Text(
                      loc.offlineMissingCaption,
                      style: AppTypography.bodySub,
                    ),
                  if (failed)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Text(
                        status,
                        style: AppTypography.body.copyWith(
                          color: context.appColors.danger,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: saved
                            ? Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton(
                                  onPressed: () => _credits(context),
                                  child: Text(loc.offlineCredits),
                                ),
                              )
                            : failed
                            ? const SizedBox.shrink()
                            : Text(status, style: AppTypography.bodyStrong),
                      ),
                      if (active || entry.state == DownloadState.queued)
                        AppIconButton(
                          icon: AppIcons.pause,
                          tooltip: loc.dlPause,
                          onPressed: () => queue.pause(entry),
                        ),
                      if (entry.state == DownloadState.paused || failed)
                        AppIconButton(
                          icon: failed ? AppIcons.refresh : AppIcons.play,
                          tooltip: failed ? loc.dlRetry : loc.dlResume,
                          onPressed: () => queue.resume(entry),
                        ),
                      if (entry.state != DownloadState.removing)
                        AppIconButton(
                          icon: saved ? AppIcons.delete02 : AppIcons.cancel01,
                          tooltip: saved ? loc.dlDelete : loc.dlCancel,
                          onPressed: () => _confirm(context, queue, [entry]),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DownloadProgress extends StatelessWidget {
  const _DownloadProgress({
    required this.value,
    required this.active,
    required this.label,
  });
  final double? value;
  final bool active;
  final String label;
  @override
  Widget build(BuildContext context) {
    final reduced = AppAnimations.disabled(context);
    return TweenAnimationBuilder<double>(
      duration: reduced ? Duration.zero : AppAnimations.normal,
      tween: Tween(begin: 0, end: value ?? 0),
      curve: AppAnimations.curve,
      builder: (context, progress, _) => LinearProgressIndicator(
        semanticsLabel: label,
        value: value == null && active && !reduced ? null : progress,
        backgroundColor: context.appColors.stroke,
        color: context.appColors.accent,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
    );
  }
}
