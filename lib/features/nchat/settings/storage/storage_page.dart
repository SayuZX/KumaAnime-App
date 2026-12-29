import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/socialService.dart';

import 'admin_usage.dart';

import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/downloads/downloads.dart'
    show NovaDownloadStorageTile;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../../backup/backup.dart';
import '../../chat_info/widgets/media/media_index.dart' show mediaName;
import '../../media/coordinator.dart';
import '../../media/local_media.dart';
import '../../media/reference.dart';
import '../controllers/settings.dart';
import '../navigation/setting_anchor.dart';
import 'cache.dart';
import 'controls.dart';
import 'downloads.dart';
import 'inventory.dart';
import 'media_policy.dart';
import 'originals_index.dart';

export 'controls.dart' show NovaStorageIndicator;

part 'originals.dart';
part 'originals_actions.dart';
part 'storage_lists.dart';
part 'storage_overview.dart';

class NChatStoragePage extends StatefulWidget {
  const NChatStoragePage({super.key, this.room});
  final String? room;

  @override
  State<NChatStoragePage> createState() => _NChatStoragePageState();
}

class _NChatStoragePageState extends State<NChatStoragePage> {
  final String? _owner = storageOwner;
  final _manager = NChatDownloads.instance;
  late Future<StorageReport> _report;
  Timer? _refresh;
  StorageReport? _previous;

  @override
  void initState() {
    super.initState();
    if (_owner != null) _report = StorageReport.load(_owner, widget.room);
    _manager.addListener(_changed);
    LocalMedia.changes.addListener(_changed);
  }

  @override
  void didUpdateWidget(NChatStoragePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room) _reload();
  }

  @override
  void dispose() {
    _manager.removeListener(_changed);
    LocalMedia.changes.removeListener(_changed);
    _refresh?.cancel();
    super.dispose();
  }

  void _changed() {
    // Invalidate eligibility immediately; only the disk scan is debounced.
    setState(() {});
    _refresh?.cancel();
    if (_owner != null && _owner == storageOwner) {
      _refresh = Timer(const Duration(milliseconds: 600), _reload);
    }
  }

  void _reload() {
    if (!mounted || _owner == null || _owner != storageOwner) return;
    _refresh?.cancel();
    setState(() => _report = StorageReport.load(_owner, widget.room));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (_owner == null || storageOwner != _owner) {
      return _StorageScaffold(
        room: widget.room,
        child: Center(child: NovaFeedback(message: loc.nstoreAccount)),
      );
    }
    return FutureBuilder<StorageReport>(
      future: _report,
      builder: (context, snapshot) {
        final waiting = snapshot.connectionState != ConnectionState.done;
        if (_owner != storageOwner) {
          return _StorageScaffold(room: widget.room, child: Center(child: NovaFeedback(message: loc.nstoreAccount)));
        }
        if (snapshot.hasData) _previous = snapshot.data;
        final report = _previous;
        if (report != null && report.room == widget.room) {
          return NChatStorageView(
            key: ValueKey((report.uid, report.room)),
            report: report,
            refreshing: waiting,
            refreshError: snapshot.error,
            onRemove: report.clear,
            onRefresh: _reload,
          );
        }
        return _StorageScaffold(
          room: widget.room,
          onRefresh: waiting ? null : _reload,
          child: Center(
            child: !waiting && snapshot.hasError
                ? NovaErrorState(error: snapshot.error!, fallback: loc.nsStorageLoadFailed, onRetry: _reload)
                : const AppLoading(),
          ),
        );
      },
    );
  }
}

class _StorageScaffold extends StatelessWidget {
  const _StorageScaffold({
    required this.room,
    required this.child,
    this.onRefresh,
    this.refreshing = false,
  });

  final String? room;
  final Widget child;
  final VoidCallback? onRefresh;
  final bool refreshing;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: room == null ? loc.nstoreStorage : loc.nstoreChatStorage,
        actions: [
          if (refreshing)
            Semantics(
              label: loc.nstoreRefresh,
              child: const SizedBox.square(
                dimension: AppSpacing.touchTarget,
                child: Center(child: AppLoading(size: AppIconSize.md)),
              ),
            )
          else
            AppIconButton(
              icon: AppIcons.refresh,
              tooltip: loc.nstoreRefresh,
              onPressed: onRefresh,
            ),
        ],
      ),
      body: child,
    );
  }
}

/// The measured view retains selection across scans of the same conversation.
class NChatStorageView extends StatefulWidget {
  const NChatStorageView({
    super.key,
    required this.report,
    required this.onRefresh,
    required this.onRemove,
    this.refreshing = false,
    this.refreshError,
  });

  final StorageReport report;
  final Object? refreshError;
  final VoidCallback onRefresh;
  final Future<int> Function(List<CacheFile>) onRemove;
  final bool refreshing;

  @override
  State<NChatStorageView> createState() => _NChatStorageViewState();
}

enum _CleanupTarget { selected, all }

class _NChatStorageViewState extends State<NChatStorageView> {
  final _selection = <CacheCategory>{};
  late StorageCleanup _cleanup;
  _CleanupTarget? _clearing;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(NChatStorageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report.uid != widget.report.uid ||
        oldWidget.report.room != widget.report.room) {
      _selection.clear();
    }
    _measure();
  }

  void _measure() {
    _cleanup = StorageCleanup(
      widget.report.files,
      NChatDownloads.instance.active,
    );
    _selection.retainWhere(_cleanup.bytes.containsKey);
  }

  Future<void> _clear(_CleanupTarget target) async {
    if (_clearing != null || widget.refreshing) return;
    final files = target == _CleanupTarget.all
        ? _cleanup.files
        : _cleanup.files.where((file) => _selection.contains(file.category));
    setState(() => _clearing = target);
    try {
      final result = await _confirmFiles(
        context,
        widget.report,
        files,
        widget.onRemove,
      );
      if (!mounted || result == _CleanupResult.cancelled) return;
      if (result == _CleanupResult.completed) _selection.clear();
      widget.onRefresh();
    } finally {
      if (mounted) setState(() => _clearing = null);
    }
  }

  Widget _destination(_View mode, {String? value}) {
    final report = widget.report;
    return SettingsAnchor(
      id: 'storage${mode.name[0].toUpperCase()}${mode.name.substring(1)}',
      child: NChatSettingsRow(
        icon: mode.icon,
        label: mode.title(AppLocalizations.of(context)),
        value: value,
        onTap: _clearing != null
            ? null
            : () async {
                await NChatRoutes.push<void>(
                  context,
                  _StorageList(mode, report),
                );
                if (mounted) widget.onRefresh();
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final report = widget.report;
    final room = report.room;
    final colors = context.appColors;
    final busy = _clearing != null || widget.refreshing || widget.refreshError != null;
    final selected = _cleanup.selectedBytes(_selection);
    final removable = _cleanup.total;
    return _StorageScaffold(
      room: room,
      refreshing: widget.refreshing,
      onRefresh: _clearing == null ? widget.onRefresh : null,
      child: UsageBody(
        children: [
          if (widget.refreshError case final error?)
            NovaErrorState(
              error: error,
              fallback: loc.nsStorageLoadFailed,
              onRetry: widget.onRefresh,
            ),
          _StorageSummary(report: report, removable: removable),
          if (report.originals case final index?)
            UsageSection(loc.nstoreManage, [
              _destination(
                _View.originals,
                value: formatTraffic(context, index.total),
              ),
              for (final kind in OriginalKind.values)
                if (index.bytes[kind] case final amount?)
                  _CategoryTile(
                    label: kind.title(loc),
                    amount: amount,
                    color: kind.color(colors),
                  ),
              _destination(_View.missing, value: '${index.missing.length}'),
            ], note: loc.nstoreOriginalsHint),
          if (room == null) const NovaDownloadStorageTile(),
          UsageSection(loc.nstoreLocal, [
            for (final c in CacheCategory.values)
              if (c.removable)
                _CategoryTile(
                  label: c.title(loc),
                  amount: report.bytes[c] ?? 0,
                  removable: _cleanup.bytes[c] ?? 0,
                  color: c.color(colors),
                  selected: _selection.contains(c),
                  onTap: busy || !_cleanup.bytes.containsKey(c)
                      ? null
                      : () => setState(() {
                          if (!_selection.remove(c)) _selection.add(c);
                        }),
                ),
          ], dividerIndent: _CategoryTile.textInset),
          const SizedBox(height: AppSpacing.md),
          _CleanupAction(
            label: loc.nstoreClearSelected,
            bytes: selected,
            primary: true,
            busy: _clearing == _CleanupTarget.selected,
            onTap: busy || selected == 0
                ? null
                : () => _clear(_CleanupTarget.selected),
          ),
          const SizedBox(height: AppSpacing.xs),
          SettingsAnchor(
            id: 'clearCache',
            child: _CleanupAction(
              label: loc.nstoreClearAll,
              bytes: removable,
              busy: _clearing == _CleanupTarget.all,
              onTap: busy || removable == 0
                  ? null
                  : () => _clear(_CleanupTarget.all),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: Text(loc.nstoreKeep, style: colors.typography.bodySub),
          ),
          UsageSection(
            loc.nstoreProtected,
            [
              if ((report.originals?.stagingBytes ?? 0) > 0)
                _CategoryTile(
                  label: '${loc.nstoreTemp} · ${loc.nstoreMedia}',
                  amount: report.originals!.stagingBytes,
                  color: CacheCategory.temporary.color(colors),
                ),
              for (final c in CacheCategory.values)
                if (!c.removable)
                  _CategoryTile(
                    label: c.title(loc),
                    amount: report.bytes[c] ?? 0,
                    color: c.color(colors),
                  ),
              if (room == null)
                _CategoryTile(
                  label: '${loc.nstoreDecorations} · ${loc.nstoreShared}',
                  amount: report.sharedDecorations,
                  color: colors.strokeStrong,
                ),
            ],
            note: loc.nstoreStorageScope,
            dividerIndent: _CategoryTile.textInset,
          ),
          UsageSection(loc.nstoreStorage, [
            if (room == null) _destination(_View.rooms),
            _destination(_View.largest),
            _destination(_View.recent),
            _destination(_View.duplicates),
            _destination(_View.transfers),
            _destination(_View.history),
            if (room == null &&
                report.uid == storageOwner &&
                const {
                  'admin',
                  'administrator',
                  'developer',
                  'owner',
                  'founder',
                }.contains(SocialService.instance.profile.role.toLowerCase()))
              NChatSettingsRow(
                icon: AppIcons.dashboardSquare01,
                label: loc.nxServer,
                onTap: () => NChatRoutes.push<void>(
                  context,
                  MediaUsagePage(owner: report.uid),
                ),
              ),
          ]),
          ListenableBuilder(
            listenable: NChatSettings.instance,
            builder: (context, _) {
              final controls = UsageControls(context, room: room);
              return Column(
                children: [
                  if (room == null)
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
      ),
    );
  }
}
