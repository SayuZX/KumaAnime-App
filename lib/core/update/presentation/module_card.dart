part of 'update_center.dart';

class _ModuleCard extends StatelessWidget {
  const _ModuleCard(this.updates, this.module, {this.summary = false});
  final UpdateController updates;
  final ModuleState module;
  final bool summary;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final core = module.id == 'core';
    final current =
        module.installedVersion ?? (core ? updates.currentVersion : null);
    final latest = module.latestVersion;
    final status = module.status;
    final active = module._transferring;
    final missing = !module._installed && status == UpdateStatus.available;
    final checking = updates.checking && !active && summary;
    final showStatus =
        !missing &&
        !(status == UpdateStatus.current &&
            (latest == null || updates.error != null));
    final tint = switch (status) {
      UpdateStatus.current || UpdateStatus.success => colors.success,
      UpdateStatus.failed || UpdateStatus.incompatible => colors.danger,
      UpdateStatus.paused => colors.warning,
      _ => colors.accent,
    };
    final icon = switch (module.id) {
      'world' => AppIcons.gameController03,
      'world.maps' || 'world.regions' => AppIcons.globe,
      'music' || 'world.audio' => AppIcons.headphones,
      'effects' || 'avatar' || 'nameplates' => AppIcons.sparkles,
      'nchat' || 'stickers' => AppIcons.bubbleChat,
      'localization' => AppIcons.languageCircle,
      'themes' || 'world.textures' || 'world.hd' => AppIcons.paintBoard,
      _ => AppIcons.layers01,
    };
    final description = summary
        ? [
            l.updateChannelName(updates.preferences.channel),
            if (module.apkArchitecture case final architecture?) architecture,
          ].join(' · ')
        : [
            current ?? l.updateNotInstalled,
            if (latest != null && current != latest)
              current == null ? latest : '${l.updateLatest}: $latest',
            if ((!core || module.fullSize == 0) &&
                module.downloadSize > 0 &&
                latest != current)
              l._bytes(module.downloadSize)
            else if (module.installedSize > 0)
              l._bytes(module.installedSize),
          ].join(' · ');
    final actions = _actions(l);
    final showNotes =
        summary &&
        module.notes.isNotEmpty &&
        !updates.mandatory &&
        status == UpdateStatus.available;
    final package =
        core &&
        updates.externalUpdate == null &&
        (module.patchCount > 0 || module.fullSize > 0) &&
        (module._pending || module._inQueue);
    final stage = checking ? l.updChecking : l._stage(module);
    return AppCard(
      key: ValueKey(module.id),
      shadowLevel: summary ? 1 : 0,
      margin: EdgeInsets.only(bottom: summary ? 0 : AppSpacing.sm),
      padding: summary ? AppSpacing.cardInsets : AppSpacing.cardInsetsCompact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (core)
                NovaMark(size: summary ? 52 : 36)
              else
                AppIcon(
                  icon,
                  color: module._world ? colors.iris : colors.sky,
                  size: 24,
                ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        l.updateModuleName(module.id),
                        style: summary ? type.title : type.subtitle,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(description, style: type.bodySub),
                    if (summary && module.androidVersionCode != null)
                      Text(
                        l._apkBuild(module.androidVersionCode!),
                        style: type.caption,
                      ),
                  ],
                ),
              ),
              AppIconButton(
                icon: AppIcons.informationCircle,
                color: colors.textSub,
                tooltip:
                    '${l.updateDetails} · ${l.updateModuleName(module.id)}',
                onPressed: () => _details(context, updates, module),
              ),
            ],
          ),
          if (summary) ...[
            const SizedBox(height: AppSpacing.md),
            _Versions(current!, latest),
            if (!package && module.downloadSize > 0 && current != latest)
              Text(
                '${l.updateSize}: ${l._bytes(module.downloadSize)}',
                style: type.bodySub,
              ),
          ],
          if (checking || showStatus)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Semantics(
                liveRegion: true,
                child: AnimatedSwitcher(
                  duration: NovaMotion.duration(context, NovaMotion.micro),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [...previous, ?current],
                  ),
                  child: Text(
                    stage,
                    key: ValueKey(stage),
                    style: type.bodyStrong.copyWith(
                      color: checking ? colors.accent : tint,
                    ),
                  ),
                ),
              ),
            ),
          if (module.fullApkOnly && status == UpdateStatus.available)
            Text(l._noPatch, style: type.bodySub),
          if (module.error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(l.updateError(error), style: type.body),
            ),
          if (status == UpdateStatus.incompatible &&
              module.minAppVersion != null)
            Text(
              '${l.updateMinimum}: ${module.minAppVersion}',
              style: type.bodySub,
            ),
          if (core && status == UpdateStatus.installing)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: LinearProgressIndicator(
                value: AppAnimations.disabled(context) ? 1 : null,
                semanticsLabel: stage,
              ),
            )
          else if (active || status == UpdateStatus.paused)
            _TransferProgress(module),
          if (package) _PackageSummary(module.downloadSize),
          if (showNotes) ...[
            const SizedBox(height: AppSpacing.md),
            Text(l.updateHighlights, style: type.bodyStrong),
            const SizedBox(height: AppSpacing.xs),
            Text(
              _firstTopic(module.notes),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: type.bodySub,
            ),
          ],
          if (actions.isNotEmpty || summary) ...[
            const SizedBox(height: AppSpacing.md),
            if (summary)
              ...actions
            else if (actions.isNotEmpty)
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: actions,
              ),
            if (core &&
                status == UpdateStatus.failed &&
                updates.canUseWebsiteInstaller)
              AppButton.secondary(
                expand: true,
                label: l._externalUpdate('website'),
                onPressed: updates.checking ? null : updates.openExternalUpdate,
              ),
            if (package &&
                module.patchCount > 0 &&
                !active &&
                (!updates.hasPreparedApk ||
                    module.error == 'installInvalid')) ...[
              if (!updates.hasPreparedApk &&
                  (status == UpdateStatus.failed ||
                      status == UpdateStatus.paused))
                AppButton.secondary(
                  expand: true,
                  label: l._redownload,
                  onPressed: updates.checking ? null : updates.redownloadPatch,
                ),
              AppButton.subtle(
                expand: true,
                label: '${l._downloadFull} · ${l._bytes(module.fullSize)}',
                onPressed: updates.checking ? null : updates.downloadFullApk,
              ),
            ],
            if (summary && !updates.mandatory && !active)
              _Check(updates, primary: actions.isEmpty),
          ],
        ],
      ),
    );
  }

  List<Widget> _actions(AppLocalizations l) {
    final id = module.id;
    final status = module.status;
    final external = id == 'core' ? updates.externalUpdate : null;
    if (external != null) {
      return [
        AppButton.primary(
          expand: true,
          label: l._externalUpdate(external),
          onPressed: updates.checking ? null : updates.openExternalUpdate,
        ),
      ];
    }
    final canPause =
        status == UpdateStatus.queued || status == UpdateStatus.downloading;
    final paused = status == UpdateStatus.paused;
    if (canPause ||
        paused ||
        (id == 'core' && status == UpdateStatus.verifying)) {
      return [
        if (canPause || paused)
          AppButton.secondary(
            label: paused ? l.dlResume : l.dlPause,
            icon: paused ? AppIcons.play : AppIcons.pause,
            onPressed: () => paused ? updates.resume(id) : updates.pause(id),
          ),
        AppButton.subtleDanger(
          label: l.dlCancel,
          onPressed: () => updates.cancel(id),
        ),
      ];
    }
    final fullDownload = module.fullApkOnly && !updates.hasPreparedApk;
    final label = switch (status) {
      UpdateStatus.failed when fullDownload => l._downloadFull,
      UpdateStatus.failed => l.dlRetry,
      UpdateStatus.restartRequired => l.usInstall,
      UpdateStatus.available when id == 'core' => l._downloadLabel(module),
      UpdateStatus.available => module._installed ? l.updateNow : l.usDownload,
      _ => null,
    };
    if (label == null) return const [];
    return [
      AppButton(
        label: label,
        variant: summary
            ? AppButtonVariant.primary
            : AppButtonVariant.secondary,
        expand: id == 'core',
        onPressed: updates.checking
            ? null
            : fullDownload
            ? updates.downloadFullApk
            : () => updates.update(id),
      ),
      if (status == UpdateStatus.failed ||
          status == UpdateStatus.restartRequired)
        AppButton.subtleDanger(
          label: l.dlCancel,
          onPressed: () => updates.cancel(id),
        ),
    ];
  }
}

class _TransferProgress extends StatelessWidget {
  _TransferProgress(ModuleState module)
    : id = module.id,
      progress = module.progress,
      speed = module.status == UpdateStatus.downloading
          ? module.bytesPerSecond
          : 0,
      remaining = module.status == UpdateStatus.downloading
          ? module.remaining
          : null;

  const _TransferProgress.world({
    required this.progress,
    required this.speed,
    required this.remaining,
  }) : id = 'world';

  final String id;
  final double progress, speed;
  final Duration? remaining;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TweenAnimationBuilder<double>(
            duration: NovaMotion.duration(context, NovaMotion.micro),
            tween: Tween(end: progress),
            curve: AppAnimations.curve,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 5,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              semanticsLabel: l.updateModuleName(id),
              color: context.appColors.accent,
              backgroundColor: context.appColors.interactive,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              '${(progress * 100).floor()}%',
              if (speed > 0) '${l._bytes(speed)}/s',
              if (remaining != null) l._eta(remaining!),
            ].join(' · '),
            style: context.appColors.typography.caption,
          ),
        ],
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check(this.updates, {this.primary = true});
  final UpdateController updates;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AppButton(
      label: updates.checking ? l.updChecking : l.updCheckTooltip,
      icon: AppIcons.refresh,
      expand: true,
      variant: primary ? AppButtonVariant.primary : AppButtonVariant.subtle,
      loading: updates.checking && !AppAnimations.disabled(context),
      onPressed: updates.checking ? null : updates.check,
    );
  }
}

class _UpdateAll extends StatelessWidget {
  const _UpdateAll(this.updates);
  final UpdateController updates;

  @override
  Widget build(BuildContext context) {
    final batch = updates.modules.where(
      (m) =>
          m._pending &&
          !m.fullApkOnly &&
          (m.id != 'core' || updates.externalUpdate == null),
    );
    if (batch.skip(1).isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: AppSpacing.cardInsetsCompact,
      child: AppButton.primary(
        label: AppLocalizations.of(context).updateAll,
        expand: true,
        onPressed: updates.checking ? null : updates.updateAll,
      ),
    );
  }
}

class _Checksums extends StatelessWidget {
  _Checksums(this.checksums) : paths = checksums.keys.toList(growable: false);

  final Map<String, String> checksums;
  final List<String> paths;

  @override
  Widget build(BuildContext context) {
    final type = context.appColors.typography;
    return Scaffold(
      appBar: FluentAppBar(title: AppLocalizations.of(context).updateChecksums),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 752),
            child: ListView.builder(
              padding: AppSpacing.cardInsets,
              itemCount: paths.length,
              itemBuilder: (context, index) {
                final path = paths[index];
                return AppCard(
                  padding: AppSpacing.cardInsets,
                  margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        path.replaceFirst(RegExp(r'\.patch$'), ''),
                        style: type.bodyStrong,
                      ),
                      SelectableText(checksums[path]!, style: type.bodySub),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _details(
  BuildContext context,
  UpdateController updates,
  ModuleState module,
) async {
  final l = AppLocalizations.of(context);
  final id = module.id;
  final name = l.updateModuleName(id);
  final type = context.appColors.typography;
  final action = await AppBottomSheet.show<String>(
    context,
    title: name,
    description: id,
    child: Builder(
      builder: (context) {
        final canManage =
            id != 'core' &&
            module._installed &&
            !updates.modules.any((m) => m._inQueue);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (label, value) in [
              (
                l.updateCurrent,
                module.installedVersion ??
                    (id == 'core'
                        ? updates.currentVersion
                        : l.updateNotInstalled),
              ),
              (l.updateLatest, module.latestVersion ?? '—'),
              if (module.minAppVersion case final minimum?)
                (l.updateMinimum, minimum),
              if (module.maxAppVersion case final maximum?)
                (l.updateMaximum, maximum),
              if (module.releaseDate case final date?)
                (l.updateDate, _date(context, date)),
              (l.updateSize, l._bytes(module.downloadSize)),
              (l.updateStorage, l._bytes(module.installedSize)),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: AppSpacing.sm,
                  children: [
                    Text(label, style: type.bodySub),
                    Text(value, style: type.bodyStrong),
                  ],
                ),
              ),
            if (module.dependencies.isNotEmpty) ...[
              _Heading(l.updateDependencies),
              for (final dependency in module.dependencies.entries)
                Text(
                  '${l.updateModuleName(dependency.key)} ${dependency.value}+',
                  style: type.body,
                ),
            ],
            if (module.checksums.isNotEmpty)
              FluentNavTile(
                icon: AppIcons.securityCheck,
                title: l.updateChecksums,
                onTap: () => _push<void>(context, _Checksums(module.checksums)),
              ),
            _Heading(l.aiChangelog),
            if (module.notes.isEmpty)
              Text(l.updateNoNotes, style: type.body)
            else
              ..._topicCards(module.notes),
            const SizedBox(height: AppSpacing.lg),
            if (canManage && module.canRollback)
              AppButton.secondary(
                expand: true,
                label: l.updateRollback,
                onPressed: () => Navigator.pop(context, 'rollback'),
              ),
            if (canManage)
              AppButton.subtleDanger(
                expand: true,
                label: l.updateRemove,
                onPressed: () => Navigator.pop(context, 'remove'),
              ),
            AppButton.text(
              label: l.sheetDone,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    ),
  );
  if (!context.mounted || action == null) return;
  final remove = action == 'remove';
  final confirmed = await AppDialog.confirm(
    context,
    title: name,
    body: remove ? l.updateRemoveBody : l.updateRollback,
    confirmLabel: remove ? l.updateRemove : l.updateRestore,
    danger: remove,
  );
  if (!confirmed) return;
  if (remove) {
    await updates.remove(id);
  } else {
    await updates.rollback(id);
  }
}
