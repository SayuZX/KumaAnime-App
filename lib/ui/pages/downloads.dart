import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/anime/downloader/types.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/data/downloadHistory.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/androidLogsPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/fileExplorer.dart';
import 'package:kumaanime/ui/pages/settingPages/logs.dart';
import 'package:kumaanime/ui/pages/watch.dart';

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key}) : _android = false;
  const DownloadsPage.android({super.key}) : _android = true;

  final bool _android;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> with SingleTickerProviderStateMixin {
  final _manager = DownloadManager();
  late final _tabs = TabController(length: 3, vsync: this,
    animationDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppAnimations.normal);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _logs() {
    if (widget._android) {
      AndroidRoutes.push(context, const AndroidLogsPage(initialTab: 1));
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => LogScreen(initialTabBarIndex: 1)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.dlTitle,
        actions: [
          AppIconButton(
            icon: AppIcons.workHistory,
            tooltip: loc.dlLogsTooltip,
            size: 48,
            onPressed: _logs,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.center,
            labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            labelStyle: palette.typography.bodyStrong,
            labelColor: palette.accent,
            unselectedLabelColor: palette.textSub,
            dividerColor: palette.stroke,
            indicatorColor: palette.accent,
            tabs: [
              ValueListenableBuilder<int>(
                valueListenable: DownloadManager.downloadsCount,
                builder: (context, count, _) => Tab(text: count > 0 ? '${loc.dlActive} ($count)' : loc.dlActive),
              ),
              Tab(text: loc.dlCompleted),
              Tab(text: loc.dlBrowse),
            ],
          ),
          Expanded(child: TabBarView(controller: _tabs, children: [
            _ActiveTab(manager: _manager, showCompleted: () => _tabs.animateTo(1)),
            _CompletedTab(android: widget._android, browse: () => _tabs.animateTo(2)),
            const FileExplorer(),
          ])),
        ]),
      ),
    );
  }
}

class _ActiveTab extends StatelessWidget {
  const _ActiveTab({required this.manager, required this.showCompleted});
  final DownloadManager manager;
  final VoidCallback showCompleted;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: DownloadManager.downloadsCount,
      builder: (context, count, _) {
        final items = DownloadManager.downloadingItems;
        return items.isEmpty
          ? AndroidStateView.empty(
              key: const ValueKey('empty'), title: loc.dlNoActive,
              compact: true, scrollable: true, actionLabel: loc.dlCompleted,
              onAction: () async => showCompleted(),
            )
          : _DownloadList(
              key: const ValueKey('queue'),
              itemCount: items.length,
              itemBuilder: (context, i) => _ActiveDownloadCard(
                key: ValueKey(items[i].id), item: items[i], manager: manager,
              ),
            );
      },
    );
  }
}

class _CompletedTab extends StatelessWidget {
  const _CompletedTab({required this.android, required this.browse});
  final bool android;
  final VoidCallback browse;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder(
      valueListenable: DownloadHistory.listenable,
      builder: (context, _, __) {
        final items = DownloadHistory.getDownloadHistory()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return AppSwap(child: items.isEmpty
          ? AndroidStateView.empty(
              key: const ValueKey('empty'), title: loc.dlNoCompleted,
              compact: true, scrollable: true, actionLabel: loc.dlBrowse,
              onAction: () async => browse(),
            )
          : _DownloadList(
              key: const ValueKey('completed'), itemCount: items.length,
              itemBuilder: (context, i) => DownloadEntry(
                key: ValueKey(items[i].id), item: items[i], android: android, canDelete: true,
              ),
            ));
      },
    );
  }
}

class _DownloadList extends StatelessWidget {
  const _DownloadList({super.key, required this.itemCount, required this.itemBuilder});
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView.separated(
          padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 24),
          itemCount: itemCount,
          separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
          itemBuilder: itemBuilder,
        ),
      ),
    );
  }
}

class _ActiveDownloadCard extends StatelessWidget {
  const _ActiveDownloadCard({super.key, required this.item, required this.manager});
  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final title = item.animeName != null && item.episodeTitle != null
        ? '${item.animeName} · ${item.episodeTitle}'
        : item.animeName ?? item.episodeTitle ?? item.fileName;
    final info = [item.resolution, item.serverName].whereType<String>().join(' · ');
    return AppSurface(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: palette.typography.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
        if (info.isNotEmpty) Text(info, style: palette.typography.caption),
        const SizedBox(height: AppSpacing.sm),
        ValueListenableBuilder<int>(
          valueListenable: item.progressNotifier,
          builder: (context, progress, _) => Row(children: [
            Expanded(child: FluentProgressBar(value: progress / 100, height: 6)),
            const SizedBox(width: AppSpacing.md),
            Text('$progress%', style: palette.typography.bodyStrong),
          ]),
        ),
        ValueListenableBuilder<DownloadStatus>(
          valueListenable: item.statusNotifier,
          builder: (context, status, _) {
            final paused = status == DownloadStatus.paused;
            final failed = status == DownloadStatus.failed;
            final label = switch (status) {
              DownloadStatus.downloading => loc.dlActive,
              DownloadStatus.paused => loc.dlPause,
              DownloadStatus.cancelled => loc.monStatusCancelled,
              DownloadStatus.failed => loc.monStatusFailed,
              DownloadStatus.completed => loc.dlCompleted,
              DownloadStatus.queued => loc.queuedDownloads,
            };
            return Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: palette.typography.caption.copyWith(
                  color: failed ? palette.danger : paused ? palette.warning : palette.textSub,
                )),
                if (status == DownloadStatus.downloading)
                  ListenableBuilder(
                    listenable: Listenable.merge([item.speedNotifier, item.etaNotifier]),
                    builder: (context, _) {
                      final metrics = [
                        if (item.speed > 0) loc.dlSpeed((item.speed / 1048576).toStringAsFixed(1)),
                        if (item.eta >= 0) loc.dlEta(item.eta),
                      ];
                      return metrics.isEmpty ? const SizedBox.shrink()
                          : Text(metrics.join(' · '), style: palette.typography.caption);
                    },
                  ),
              ])),
              if (failed)
                AppIconButton(
                  tooltip: loc.dlRetry, icon: AppIcons.refresh, size: 48, tonal: true,
                  onPressed: () => manager.retryDownload(item.id),
                )
              else
                AppIconButton(
                  tooltip: paused ? loc.dlResume : loc.dlPause,
                  icon: paused ? AppIcons.play : AppIcons.pause,
                  size: 48, tonal: true,
                  onPressed: () => paused ? manager.resumeDownload(item.id) : manager.pauseDownload(item.id),
                ),
              const SizedBox(width: AppSpacing.sm),
              AppIconButton(
                tooltip: loc.dlCancel, icon: AppIcons.cancel01, size: 48,
                onPressed: () => manager.cancelDownload(item.id),
              ),
            ]);
          },
        ),
      ]),
    );
  }
}

class DownloadEntry extends StatelessWidget {
  const DownloadEntry({super.key, required this.item, required this.android, this.canDelete = false});
  final DownloadHistoryItem item;
  final bool android;
  final bool canDelete;

  Future<void> _open(BuildContext context) async {
    final filepath = item.filePath;
    if (filepath == null || !await File(filepath).exists()) {
      if (context.mounted) {
        AppNotification.error(AppLocalizations.of(context).dlFileNotFound);
      }
      return;
    }
    if (!context.mounted) return;
    final dot = item.fileName.lastIndexOf('.');
    final filename = dot > 0 ? item.fileName.substring(0, dot) : item.fileName;
    if (android) {
      await AndroidRoutes.openLocalFile(context, filepath, filename);
      return;
    }
    final controller = Platform.isAndroid ? BetterPlayerWrapper() : FvpWrapper();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (context) => MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (context) => PlayerDataProvider(
              initialStreams: [],
              initialStream: VideoStream(quality: 'default', url: filepath, server: 'local', backup: false),
              epLinks: [],
              showTitle: filename.split(' EP ').first,
              showId: 0,
              selectedSource: 'default',
              startIndex: 0,
              altDatabases: [],
              preferDubs: false,
              lastWatchDuration: null,
            ),
          ),
          ChangeNotifierProvider(create: (context) => PlayerProvider(controller, true)),
        ],
        child: Watch(controller: controller, localSource: true),
      ),
    ));
  }

  Future<void> _delete(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.dlDeleteTitle,
      body: loc.dlDeleteConfirm(item.fileName),
      confirmLabel: loc.dlDelete,
      cancelLabel: loc.dlCancel,
      danger: true,
    );
    if (!confirmed) return;
    try {
      final path = item.filePath;
      if (path != null) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      await DownloadHistory.removeItem(item.id);
    } on FileSystemException {
      AppNotification.error(loc.stateErrorGeneric);
    }
  }

  String _size(int bytes) {
    if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1073741824) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    return '${(bytes / 1073741824).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final detail = [
      if (item.resolution != null) item.resolution!,
      if (item.size > 0) _size(item.size),
      if (item.serverName != null) item.serverName!,
    ].join(' · ');
    return AppAnimatedCard(
      onTap: () => _open(context),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(children: [
        Container(
          width: 44, height: 44,
          decoration: BoxDecoration(color: palette.accentSoft, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Semantics(label: loc.dlOpen, child: AppIcon(AppIcons.play, size: AppIconSize.lg, color: palette.accent)),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.fileName, maxLines: 2, overflow: TextOverflow.ellipsis, style: palette.typography.bodyStrong),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: palette.typography.caption),
          ],
        ])),
        if (canDelete)
          AppIconButton(
            icon: AppIcons.delete02, size: 48, iconSize: AppIconSize.md,
            tooltip: loc.dlDelete, onPressed: () => _delete(context),
          ),
      ]),
    );
  }
}
