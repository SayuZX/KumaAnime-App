part of 'update_center.dart';

String _free(AppLocalizations l, int? available) =>
    '${l.updateFree}: ${available == null ? '—' : l._bytes(available)}';

class _Storage extends StatelessWidget {
  const _Storage(this.updates);
  final UpdateController updates;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: FluentTile(
        icon: AppIcons.hdd,
        title: '${l.updateStorage}: ${l._bytes(updates.storageBytes)}',
        description: _free(l, updates.availableStorage),
        trailing: AppIconButton(
          icon: AppIcons.refresh,
          tooltip: l.updateFree,
          onPressed: updates.refreshStorage,
        ),
      ),
    );
  }
}

List<Widget> _world(
  BuildContext context,
  UpdateController updates, {
  required bool enter,
}) {
  final l = AppLocalizations.of(context);
  final prefs = updates.preferences;
  final packs = updates.modules.where((m) => m._world);
  final required = packs.where((m) => m.required);
  final optional = packs.where((m) => !m.required);
  final selected = packs.where(
    (m) =>
        m.required ||
        m.id == 'world' ||
        (m.id == 'world.hd' && prefs.quality == 'high'),
  );
  final needed = selected.where(
    (m) => !m._installed || m._pending || m._inQueue,
  );
  final size = needed.fold(0, (sum, m) => sum + m.downloadSize);
  final available = updates.availableStorage;
  final queued = packs.where(
    (m) => m._transferring || m.status == UpdateStatus.paused,
  );
  final busy = queued.isNotEmpty;
  final full = !busy && available != null && available < size;
  final quality = {'standard': l.novaSettingsStandard, 'high': l.nstoreHigh};
  final type = context.appColors.typography;
  return [
    AppCard(
      shadowLevel: 1,
      padding: AppSpacing.cardInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (updates.worldReady)
            Text(l.updateWorldReady, style: type.subtitle),
          if (needed.isNotEmpty)
            Text('${l.updateSize}: ${l._bytes(size)}', style: type.subtitle),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(child: Text(_free(l, available), style: type.bodySub)),
              AppIconButton(
                icon: AppIcons.refresh,
                tooltip: l.updateFree,
                onPressed: updates.refreshStorage,
              ),
            ],
          ),
          if (full)
            Text(
              l.updateError('storage'),
              style: type.body.copyWith(color: context.appColors.danger),
            ),
          if (busy) _WorldProgress(queued),
          if (needed.isNotEmpty || (updates.worldReady && enter))
            const SizedBox(height: AppSpacing.md),
          if (needed.isNotEmpty && !busy)
            AppButton(
              expand: true,
              label: updates.worldReady ? l.updateAll : l.updateWorld,
              onPressed:
                  full ||
                      updates.checking ||
                      needed.any((m) => m.status == UpdateStatus.incompatible)
                  ? null
                  : updates.installWorld,
            ),
          if (updates.worldReady && enter)
            AppButton.primary(
              label: l.updatePlay,
              expand: true,
              onPressed: () => Navigator.pop(context, true),
            ),
        ],
      ),
    ),
    const SizedBox(height: AppSpacing.md),
    _Group([
      FluentNavTile(
        icon: AppIcons.gameController03,
        title: l.updateGraphics,
        description: quality[prefs.quality],
        onTap: () async {
          final value = await AppBottomSheet.choose(
            context,
            title: l.updateGraphics,
            choices: quality,
            selected: prefs.quality,
          );
          if (value != null && value != prefs.quality) {
            await updates.savePreferences(
              updates.preferences.copyWith(quality: value),
            );
          }
        },
      ),
      _WifiOnly(updates),
    ]),
    if (packs.isEmpty)
      _Empty(updates.checking ? l.updChecking : l.updateNoPacks),
    if (required.isNotEmpty) _Heading(l.updateRequiredPacks),
    for (final module in required) _ModuleCard(updates, module),
    if (optional.isNotEmpty) _Heading(l.updateOptionalPacks),
    for (final module in optional) _ModuleCard(updates, module),
    _Check(updates),
  ];
}

class _WorldProgress extends StatelessWidget {
  const _WorldProgress(this.modules);
  final Iterable<ModuleState> modules;

  @override
  Widget build(BuildContext context) {
    var size = 0;
    var received = 0.0;
    var speed = 0.0;
    var paused = false;
    for (final module in modules) {
      size += module.downloadSize;
      received += module.downloadSize * module.progress;
      if (module.status == UpdateStatus.downloading)
        speed += module.bytesPerSecond;
      if (module.status == UpdateStatus.paused) paused = true;
    }
    return _TransferProgress.world(
      progress: size > 0 ? received / size : 0,
      speed: speed,
      remaining: speed > 0 && !paused
          ? Duration(seconds: ((size - received) / speed).ceil())
          : null,
    );
  }
}

class _WifiOnly extends StatelessWidget {
  const _WifiOnly(this.updates);
  final UpdateController updates;

  @override
  Widget build(BuildContext context) => FluentSwitchTile(
    title: AppLocalizations.of(context).offlineWifi,
    value: updates.preferences.wifiOnly,
    onChanged: (value) =>
        updates.savePreferences(updates.preferences.copyWith(wifiOnly: value)),
  );
}

List<Widget> _preferences(
  BuildContext context,
  UpdateController updates, {
  required VoidCallback storage,
}) {
  final l = AppLocalizations.of(context);
  final prefs = updates.preferences;
  final channels = {
    for (final channel in updateChannels)
      if (channel != 'internal' || updates.internalAllowed)
        channel: l.updateChannelName(channel),
  };
  return [
    _Group([
      FluentNavTile(
        icon: AppIcons.layers01,
        title: l.updateChannel,
        description: l.updateChannelName(prefs.channel),
        onTap: () async {
          final channel = await AppBottomSheet.choose(
            context,
            title: l.updateChannel,
            choices: channels,
            selected: prefs.channel,
          );
          if (channel == null || channel == prefs.channel) return;
          if (!context.mounted) return;
          if (updates.modules.any((m) => m._inQueue)) {
            final change = await AppDialog.confirm(
              context,
              title: l.updateChannelName(channel),
              body: l.updateChannelWarning,
              confirmLabel: l.cbContinue,
              danger: true,
            );
            if (!change) return;
          }
          await updates.savePreferences(
            updates.preferences.copyWith(channel: channel),
          );
        },
      ),
      FluentSwitchTile(
        title: l.updateAutoCheck,
        value: prefs.autoCheck,
        onChanged: (v) => updates.savePreferences(prefs.copyWith(autoCheck: v)),
      ),
      FluentSwitchTile(
        title: l.updateNotifications,
        value: prefs.notifications,
        onChanged: (v) =>
            updates.savePreferences(prefs.copyWith(notifications: v)),
      ),
    ]),
    _Heading(l.dlTitle),
    _Group([
      FluentSwitchTile(
        title: l.updateAutoDownload,
        value: prefs.autoDownload,
        onChanged: (v) =>
            updates.savePreferences(prefs.copyWith(autoDownload: v)),
      ),
      FluentSwitchTile(
        title: l.updateAutoOptional,
        value: prefs.autoOptional,
        onChanged: (v) =>
            updates.savePreferences(prefs.copyWith(autoOptional: v)),
      ),
      _WifiOnly(updates),
      FluentSwitchTile(
        title: l.updateMobileData,
        value: prefs.mobileData,
        onChanged: (v) =>
            updates.savePreferences(prefs.copyWith(mobileData: v)),
      ),
      FluentSwitchTile(
        title: l.updateCharging,
        value: prefs.chargingOnly,
        onChanged: (v) =>
            updates.savePreferences(prefs.copyWith(chargingOnly: v)),
      ),
      FluentSwitchTile(
        title: l.updateBackground,
        value: prefs.background,
        onChanged: (v) =>
            updates.savePreferences(prefs.copyWith(background: v)),
      ),
    ]),
    _Heading(l.nstoreStorage),
    _Group([
      FluentNavTile(
        icon: AppIcons.hdd,
        title: l.updateResources,
        description: '${l.updateStorage}: ${l._bytes(updates.storageBytes)}',
        onTap: storage,
      ),
      _ClearCache(updates),
    ]),
  ];
}

class _ClearCache extends StatelessWidget {
  const _ClearCache(this.updates);
  final UpdateController updates;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final failed = updates.core.status == UpdateStatus.failed;
    final busy = updates.modules.any(
      (m) => m._inQueue && !(failed && m.id == 'core'),
    );
    return FluentTile(
      icon: AppIcons.eraser,
      title: l.updateClear,
      enabled: !busy,
      onTap: () async {
        final clear = await AppDialog.confirm(
          context,
          title: l.updateClear,
          body: l.updateClearBody,
          confirmLabel: l.caClear,
        );
        if (!clear) return;
        if (failed && updates.core.status == UpdateStatus.failed) {
          await updates.cancel('core');
        }
        await updates.clearCache();
      },
    );
  }
}
