import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:hive/hive.dart';
import 'package:kumaanime/features/content/downloads/downloads.dart'
    show NovaDownloadStorageTile;
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaSettingsCard;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import 'cache.dart';
import 'controls.dart';
import 'downloads.dart';
import 'inventory.dart';
import 'media_policy.dart';

export 'controls.dart' show NChatStorageIndicator;

part 'storage_lists.dart';

class NChatStoragePage extends StatefulWidget {
  const NChatStoragePage({super.key, this.room});
  final String? room;

  @override
  State<NChatStoragePage> createState() => _NChatStoragePageState();
}

extension _CacheLabel on CacheCategory {
  String title(AppLocalizations l) => switch (this) {
    CacheCategory.images => l.nstoreImages,
    CacheCategory.videos => l.nstoreVideos,
    CacheCategory.audio => l.nstoreAudio,
    CacheCategory.voice => l.nstoreVoice,
    CacheCategory.documents => l.nstoreDocuments,
    CacheCategory.stickers => l.nstoreStickers,
    CacheCategory.thumbnails => l.nstoreThumbnails,
    CacheCategory.temporary => l.nstoreTemp,
    CacheCategory.wallpapers => l.nstoreWallpapers,
    CacheCategory.database => l.nstoreDatabase,
  };

  Color get color => switch (this) {
    CacheCategory.images => AppTokens.sky,
    CacheCategory.videos => AppTokens.iris,
    CacheCategory.audio => AppTokens.peach,
    CacheCategory.voice => AppTokens.success,
    CacheCategory.documents => NChatTokens.accent,
    CacheCategory.stickers => AppTokens.warning,
    CacheCategory.thumbnails => AppTokens.accentBorder,
    CacheCategory.temporary => AppTokens.danger,
    CacheCategory.wallpapers => AppTokens.textSub,
    CacheCategory.database => AppTokens.strokeStrong,
  };
}

Future<bool> _confirmFiles(
  BuildContext context,
  StorageReport report,
  List<CacheFile> files,
) async {
  final loc = AppLocalizations.of(context);
  if (storageOwner != report.uid || files.isEmpty) return false;
  final label = formatTraffic(context, fileBytes(files));
  final approved = await AppDialog.confirm(
    context,
    title: loc.nstoreConfirm(label),
    body: report.room == null ? loc.nstoreClearAccount : loc.nstoreClearRoom,
    confirmLabel: loc.nstoreClear,
    danger: true,
  );
  if (!approved || !context.mounted || storageOwner != report.uid) return false;
  try {
    final freed = await NChatDownloads.instance.remove(
      report.uid,
      files,
      room: report.room,
    );
    if (context.mounted) {
      if (freed == 0) {
        AppNotification.info(loc.nstoreSkipped);
      } else {
        AppNotification.success(loc.nstoreFreed(formatTraffic(context, freed)));
      }
    }
    return true;
  } on FileSystemException {
    AppNotification.error(loc.stateErrorGeneric);
  } on HiveError {
    AppNotification.error(loc.stateErrorGeneric);
  } on PlatformException {
    AppNotification.error(loc.stateErrorGeneric);
  }
  return false;
}

class _NChatStoragePageState extends State<NChatStoragePage> {
  final String? _owner = storageOwner;
  final _selection = <CacheCategory>{};
  final _manager = NChatDownloads.instance;
  late Future<StorageReport> _report;
  bool _clearing = false;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    if (_owner != null) _report = StorageReport.load(_owner, widget.room);
    _manager.addListener(_changed);
  }

  @override
  void didUpdateWidget(NChatStoragePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room) {
      _selection.clear();
      _reload();
    }
  }

  @override
  void dispose() {
    _manager.removeListener(_changed);
    _refresh?.cancel();
    super.dispose();
  }

  void _changed() {
    if (_owner != storageOwner) {
      setState(() {});
      return;
    }
    _refresh?.cancel();
    _refresh = Timer(const Duration(milliseconds: 600), _reload);
  }

  void _reload() {
    if (!mounted || _owner == null || _owner != storageOwner) return;
    _refresh?.cancel();
    setState(() => _report = StorageReport.load(_owner, widget.room));
  }

  Future<void> _clear(StorageReport report, List<CacheFile> files) async {
    if (_clearing || files.isEmpty) return;
    setState(() => _clearing = true);
    final changed = await _confirmFiles(context, report, files);
    if (!mounted) return;
    setState(() {
      _clearing = false;
      if (changed) _selection.clear();
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: widget.room == null ? loc.nstoreStorage : loc.nstoreChatStorage,
        actions: [
          AppIconButton(
            icon: AppIcons.refresh,
            tooltip: loc.nstoreRefresh,
            onPressed: _clearing || _owner == null ? null : _reload,
          ),
        ],
      ),
      body: _owner == null || storageOwner != _owner
          ? Center(child: Text(loc.nstoreAccount))
          : FutureBuilder<StorageReport>(
              future: _report,
              builder: (context, snapshot) {
                if (snapshot.hasError)
                  return Center(
                    child: TextButton(
                      onPressed: _reload,
                      child: Text('${loc.stateErrorGeneric} · ${loc.retry}'),
                    ),
                  );
                final report = snapshot.data;
                if (report == null || report.room != widget.room)
                  return const Center(child: AppLoading());
                return _body(report, loc);
              },
            ),
    );
  }

  Widget _body(StorageReport report, AppLocalizations loc) {
    final removable = report.files
        .where((f) => !_manager.active(f.record.id))
        .toList(growable: false);
    final selected = removable
        .where((f) => _selection.contains(f.category))
        .toList(growable: false);
    final eligible = removable.map((e) => e.category).toSet();
    final name = report.names[widget.room];
    return UsageBody(
      children: [
        NovaSettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                name ??
                    (widget.room == null
                        ? loc.nstoreTotalStorage
                        : loc.nstoreChatStorage),
                style: AppTypography.bodySub,
              ),
              Text(
                formatTraffic(context, report.total),
                style: AppTypography.display,
              ),
              const SizedBox(height: AppSpacing.md),
              NChatStorageIndicator(
                parts: [
                  for (final c in CacheCategory.values)
                    (report.bytes[c] ?? 0, c.color),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (report.available case final space?)
                Text(
                  loc.nstoreFree(formatTraffic(context, space)),
                  style: AppTypography.bodySub,
                ),
              Text(
                loc.nstoreReclaim(formatTraffic(context, fileBytes(removable))),
                style: AppTypography.bodyStrong,
              ),
            ],
          ),
        ),
        if (widget.room == null) const NovaDownloadStorageTile(),
        UsageSection(loc.nstoreLocal, [
          for (final c in CacheCategory.values)
            if (c.removable)
              _CategoryTile(
                label: c.title(loc),
                amount: report.bytes[c] ?? 0,
                color: c.color,
                selected: _selection.contains(c) && eligible.contains(c),
                onChanged: !eligible.contains(c) || _clearing
                    ? null
                    : (next) => setState(() {
                        if (next) {
                          _selection.add(c);
                        } else {
                          _selection.remove(c);
                        }
                      }),
              ),
          NChatSettingsAction(
            label: loc.nstoreClearSelected,
            icon: AppIcons.delete02,
            badge: formatTraffic(context, fileBytes(selected)),
            destructive: true,
            onTap: selected.isEmpty || _clearing
                ? null
                : () => _clear(report, selected),
          ),
          SettingsAnchor(
            id: 'clearCache',
            child: NChatSettingsAction(
              label: loc.nstoreClearAll,
              busy: _clearing,
              destructive: true,
              badge: formatTraffic(context, fileBytes(removable)),
              onTap: removable.isEmpty || _clearing
                  ? null
                  : () => _clear(report, removable),
            ),
          ),
        ], note: loc.nstoreKeep),
        UsageSection(loc.nstoreProtected, [
          for (final c in CacheCategory.values)
            if (!c.removable)
              _CategoryTile(
                label: c.title(loc),
                amount: report.bytes[c] ?? 0,
                color: c.color,
              ),
          if (widget.room == null)
            NChatSettingsRow(
              label: '${loc.nstoreDecorations} · ${loc.nstoreShared}',
              value: formatTraffic(context, report.sharedDecorations),
            ),
        ], note: loc.nstoreStorageScope),
        UsageSection(loc.nstoreManage, [
          for (final mode in _View.values)
            if (widget.room == null || mode != _View.rooms)
              SettingsAnchor(
                id: 'storage${mode.name[0].toUpperCase()}${mode.name.substring(1)}',
                child: NChatSettingsRow(
                  icon: mode.icon,
                  label: mode.title(loc),
                  onTap: () async {
                    await NChatRoutes.push<void>(
                      context,
                      _StorageList(mode, report),
                    );
                    _reload();
                  },
                ),
              ),
        ]),
        ListenableBuilder(
          listenable: NChatSettings.instance,
          builder: (context, _) {
            final controls = UsageControls(context, room: widget.room);
            return Column(
              children: [
                if (widget.room == null)
                  UsageSection(loc.nstoreCleanup, [
                    controls.toggle('autoCleanup', loc.nstoreAutoCleanup),
                    controls.choice('cacheLimitMB', loc.nstoreLimit, {
                      0: loc.nstoreNoLimit,
                      for (final n in [128, 512, 1024, 2048, 4096])
                        n: formatTraffic(context, n * mib),
                    }),
                    controls.retention(),
                  ], note: loc.nstoreCleanupNote),
                controls.autoDownloads(),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.amount,
    required this.color,
    this.selected,
    this.onChanged,
  });
  final String label;
  final int amount;
  final Color color;
  final bool? selected;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!selected!),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                  ),
                  child: const SizedBox.square(dimension: AppSpacing.itemLoose),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(label, style: NChatText.row)),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    formatTraffic(context, amount),
                    textAlign: TextAlign.end,
                    style: AppTypography.bodyStrong,
                  ),
                ),
                if (selected != null)
                  Checkbox(
                    value: selected,
                    onChanged: onChanged == null
                        ? null
                        : (value) => onChanged!(value == true),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
