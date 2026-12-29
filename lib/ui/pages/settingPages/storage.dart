import 'package:file_picker/file_picker.dart';
import 'package:kumaanime/core/anime/registry/providerRegistry.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/controllers/settings_cache_policy.dart';
import 'package:kumaanime/features/settings/widgets/preference_controls.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/sources.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/ui/pages/settingPages/plugin.dart';
import 'package:material_ui/material_ui.dart';

class StorageSetting extends StatefulWidget {
  const StorageSetting({
    super.key,
    this.embedded = false,
    this.android = false,
  });
  final bool embedded;
  final bool android;

  @override
  State<StorageSetting> createState() => _StorageSettingState();
}

class _StorageSettingState extends State<StorageSetting> {
  static const _keys = ['maxCacheSizeMb', 'autoClearCacheOnExit'];
  bool _clearing = false;

  Future<void> _write(SettingsModal change) async {
    if (!await saveSettings(change)) return;
    if (change.maxCacheSizeMb != null) SettingsCachePolicy.applyLimit();
    if (mounted) setState(() {});
  }

  Future<void> _clearAll() async {
    final l = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: l.stgClearAllLocalData,
      body: l.stgClearAllLocalDataConfirm,
      confirmLabel: l.stgClear,
      cancelLabel: l.stgCancel,
      danger: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _clearing = true);
    try {
      await SettingsCachePolicy.clearImages();
      ProviderRegistry.instance.cache.clear();
      if (mounted) AppNotification.success(l.novaSettingsCacheCleared);
    } on Exception {
      if (mounted) AppNotification.error(l.stateErrorGeneric);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = currentUserSettings;
    final bytes = PaintingBinding.instance.imageCache.currentSizeBytes;
    return SettingsDetail(
      title: l.novaSettingsStorage,
      embedded: widget.embedded,
      children: [
        DownloadPreferences(android: widget.android),
        FluentOverline(l.stgStorageCache),
        SettingsRows(
          children: [
            SettingsRow(
              icon: AppIcons.database,
              tone: colors.iris,
              title: l.stgInMemoryImageCache,
              detail:
                  '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB · ${l.stgInMemoryImageCacheDesc}',
            ),
            PreferenceSlider(
              icon: AppIcons.hdd,
              title: l.stgMaxCacheSize,
              value: (s?.maxCacheSizeMb ?? 512).toDouble(),
              min: 128,
              max: 2048,
              divisions: 30,
              unit: ' MB',
              onCommit: (mb) => _write(SettingsModal(maxCacheSizeMb: mb)),
            ),
            SettingsSwitch(
              icon: AppIcons.repeat,
              tone: colors.sky,
              title: l.stgAutoClearCacheOnExit,
              detail: l.stgAutoClearCacheOnExitDesc,
              value: s?.autoClearCacheOnExit ?? false,
              onChanged: (v) => _write(SettingsModal(autoClearCacheOnExit: v)),
            ),
            SettingsRow(
              icon: AppIcons.eraser,
              tone: colors.peach,
              title: l.stgClearImageCache,
              detail: l.stgClearImageCacheDesc,
              onTap: () {
                SettingsCachePolicy.clearMemory();
                setState(() {});
                AppNotification.success(l.stgImageCacheCleared);
              },
            ),
            SettingsRow(
              icon: AppIcons.delete02,
              tone: colors.danger,
              title: l.stgClearAllLocalData,
              detail: l.stgClearAllLocalDataDesc,
              onTap: _clearing ? null : _clearAll,
              trailing: _clearing ? const AppLoading(size: 18) : null,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.stgResetStorage, () async {
          if (!await saveSettings(SettingsModal(), reset: _keys)) return;
          SettingsCachePolicy.applyLimit();
          if (mounted) {
            setState(() {});
            AppNotification.success(l.stgStorageReset);
          }
        }),
      ],
    );
  }
}

class DownloadPreferences extends StatefulWidget {
  const DownloadPreferences({super.key, required this.android});
  final bool android;

  @override
  State<DownloadPreferences> createState() => _DownloadPreferencesState();
}

class _DownloadPreferencesState extends State<DownloadPreferences> {
  Future<bool> _write(SettingsModal change) async {
    if (!await saveSettings(change)) return false;
    if (mounted) setState(() {});
    return true;
  }

  Future<void> _pickPath() async {
    final l = AppLocalizations.of(context);
    // ignore: deprecated_member_use
    final path = await FilePicker.getDirectoryPath();
    if (path == null || !mounted) return;
    if (!await _write(SettingsModal(downloadPath: path))) return;
    if (mounted && widget.android) AppNotification.info(l.genAllowAllFilesHint);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = currentUserSettings;
    final sources = SourceManager.instance;
    final available = sources.sources.isEmpty
        ? sources.inbuiltSources
        : sources.sources;
    final selected = s?.preferredProvider ?? available.firstOrNull?.identifier;
    final name = available
        .where((source) => source.identifier == selected)
        .firstOrNull
        ?.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(l.genDownloadsProviders),
        SettingsRows(
          children: [
            SettingsRow(
              icon: AppIcons.folder01,
              tone: colors.sky,
              title: l.downloadPath,
              detail:
                  s?.downloadPath ??
                  (widget.android
                      ? '/storage/emulated/0/Download/KumaAnime'
                      : l.audioStatusDefault),
              onTap: _pickPath,
            ),
            SettingsSwitch(
              icon: AppIcons.zap,
              tone: colors.warning,
              title: l.fasterDownloading,
              detail: l.fasterDownloadingDesc,
              value: s?.fasterDownloads ?? false,
              onChanged: (v) => _write(SettingsModal(fasterDownloads: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.layers01,
              tone: colors.success,
              title: l.queuedDownloads,
              detail: l.queuedDownloadsDesc,
              value: s?.useQueuedDownloads ?? false,
              onChanged: (v) => _write(SettingsModal(useQueuedDownloads: v)),
            ),
            SettingsRow(
              icon: AppIcons.serverStack01,
              tone: colors.iris,
              title: l.manageProviders,
              detail: '${l.defaultProvider}: ${name ?? l.genDnsAuto}',
              onTap: () async {
                await Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const PluginPage()));
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
      ],
    );
  }
}
