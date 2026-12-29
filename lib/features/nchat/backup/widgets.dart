part of 'backup.dart';

String _date(BuildContext context, DateTime date) =>
    DateFormat.yMMMd(Localizations.localeOf(context).languageCode)
        .add_jm()
        .format(date.toLocal());

class _Progress extends StatelessWidget {
  const _Progress({required this.service});
  final ChatBackup service;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder<BackupProgress>(
      valueListenable: service.progress,
      builder: (context, progress, _) {
        final stage = progress.stage;
        final paused = service.paused;
        if (stage == BackupStage.idle && !paused)
          return const SizedBox.shrink();
        final active =
            stage == BackupStage.saving ||
            stage == BackupStage.chats ||
            stage == BackupStage.media;
        final label = paused
            ? loc.nstorePaused
            : switch (stage) {
                BackupStage.checking => loc.nbChecking,
                BackupStage.saving => loc.nbSaving,
                BackupStage.verifying => loc.nbCheckingFiles,
                BackupStage.chats => loc.nbChatsRestoring,
                BackupStage.media => loc.nbMediaRestoring,
                BackupStage.saved => loc.nbDone,
                BackupStage.restored => loc.nbRestored,
                BackupStage.idle => '',
              };
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  label,
                  style: context.appColors.typography.bodyStrong,
                ),
              ),
              if (service.busy) ...[
                const SizedBox(height: AppSpacing.sm),
                LinearProgressIndicator(
                  value: active || paused || progress.fraction == 1
                      ? progress.fraction
                      : null,
                  color: context.appColors.accent,
                  backgroundColor: context.appColors.stroke,
                ),
                if (active)
                  Text(
                    '${(progress.fraction * 100).floor()}%',
                    style: context.appColors.typography.bodySub,
                  ),
                if (stage == BackupStage.saving && !paused)
                  AppButton.text(
                    expand: true,
                    label: loc.nstorePause,
                    onPressed: () => service.pause(service.owner!),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _VersionDetails extends StatelessWidget {
  const _VersionDetails({
    required this.version,
    required this.onRestore,
    this.onDelete,
  });
  final BackupVersion version;
  final VoidCallback? onRestore, onDelete;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return UsageSection(loc.nbRestore, [
      NChatSettingsRow(label: loc.nbDate, value: _date(context, version.date)),
      NChatSettingsRow(
        label: loc.nbSize,
        value: formatTraffic(context, version.size),
      ),
      NChatSettingsRow(label: loc.nbCount, value: '${version.rooms}'),
      NChatSettingsRow(label: loc.nbMedia, value: '${version.media}'),
      NChatSettingsRow(
        label: loc.nbRestoreSize,
        value: formatTraffic(
          context,
          version.blocks.fold<int>(
            0,
            (sum, block) => sum + block.size + BackupKey.overhead,
          ),
        ),
      ),
      NChatSettingsAction(
        label: loc.nbRestore,
        icon: AppIcons.download01,
        onTap: onRestore,
      ),
      if (onDelete != null)
        NChatSettingsAction(
          label: loc.nbDelete,
          destructive: true,
          onTap: onDelete,
        ),
    ], note: loc.nbRestoreHint);
  }
}

class BackupOptions extends StatelessWidget {
  const BackupOptions({
    super.key,
    required this.policy,
    required this.onChanged,
  });
  final BackupPolicy policy;
  final ValueChanged<BackupPolicy>? onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final categories = {
      CacheCategory.images: loc.nstoreImages,
      CacheCategory.videos: loc.nstoreVideos,
      CacheCategory.audio: loc.nstoreAudio,
      CacheCategory.voice: loc.nstoreVoice,
      CacheCategory.documents: '${loc.nstoreDocuments} · ${loc.nstoreFiles}',
      CacheCategory.stickers: loc.nstoreStickers,
    };
    final frequency = {
      BackupFrequency.never: loc.nbNever,
      BackupFrequency.manual: loc.nbManual,
      BackupFrequency.daily: loc.nbDaily,
      BackupFrequency.weekly: loc.nbWeekly,
      BackupFrequency.monthly: loc.nbMonthly,
    };
    Widget toggle(
      String label,
      bool value,
      BackupPolicy Function(bool) change,
    ) => NChatSettingsToggle(
      label: label,
      value: value,
      onChanged: onChanged == null ? null : (next) => onChanged!(change(next)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UsageSection(loc.nbAutomatic, [
          NChatSettingsRow(
            label: loc.nbFrequency,
            value: frequency[policy.frequency],
            onTap: onChanged == null
                ? null
                : () async {
                    final next = await AppBottomSheet.choose(
                      context,
                      title: loc.nbFrequency,
                      choices: frequency,
                      selected: policy.frequency,
                    );
                    if (next != null && context.mounted)
                      onChanged!(policy.withChanges(frequency: next));
                  },
          ),
          NChatSettingsRow(
            label: loc.nbNetwork,
            value: policy.wifi ? loc.offlineWifi : loc.nbMobile,
            onTap: onChanged == null
                ? null
                : () async {
                    final next = await AppBottomSheet.choose(
                      context,
                      title: loc.nbNetwork,
                      choices: {true: loc.offlineWifi, false: loc.nbMobile},
                      selected: policy.wifi,
                    );
                    if (next != null && context.mounted)
                      onChanged!(policy.withChanges(wifi: next));
                  },
          ),
          toggle(
            loc.nbCharging,
            policy.charging,
            (v) => policy.withChanges(charging: v),
          ),
        ], note: loc.nbSchedule),
        UsageSection(loc.nbContent, [
          NChatSettingsRow(
            label: loc.nbChats,
            trailing: AppIcon(
              AppIcons.checkmarkCircle01,
              color: context.appColors.success,
            ),
          ),
          toggle(
            loc.nbPreferences,
            policy.preferences,
            (v) => policy.withChanges(preferences: v),
          ),
          toggle(
            loc.nstoreWallpapers,
            policy.wallpapers,
            (v) => policy.withChanges(wallpapers: v),
          ),
          toggle(
            loc.nbInclude,
            policy.includeMedia,
            (v) => policy.withChanges(includeMedia: v),
          ),
          if (policy.includeMedia)
            for (final entry in categories.entries)
              toggle(entry.value, policy.media.contains(entry.key), (v) {
                final selection = {...policy.media};
                if (v) {
                  selection.add(entry.key);
                } else {
                  selection.remove(entry.key);
                }
                return policy.withChanges(media: selection);
              }),
        ], note: loc.nbScope),
      ],
    );
  }
}
