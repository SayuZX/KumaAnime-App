part of 'storage_page.dart';

enum _View {
  originals(AppIcons.folder01),
  missing(AppIcons.cloudServer),
  rooms(AppIcons.bubbleChat),
  largest(AppIcons.chartBarLine),
  recent(AppIcons.clock01),
  duplicates(AppIcons.copy01),
  transfers(AppIcons.download01),
  history(AppIcons.workHistory);

  const _View(this.icon);
  final Object icon;
  String title(AppLocalizations l) => switch (this) {
    originals => l.nstoreOriginals,
    missing => l.nstoreMissing,
    rooms => l.nstoreRooms,
    largest => l.nstoreLargest,
    recent => l.nstoreRecent,
    duplicates => l.nstoreDuplicates,
    transfers => l.nstoreTransfers,
    history => l.nstoreHistory,
  };
}

class _StorageList extends StatefulWidget {
  const _StorageList(this.view, this.initial);
  final _View view;
  final StorageReport initial;
  @override
  State<_StorageList> createState() => _StorageListState();
}

class _StorageListState extends State<_StorageList> {
  final _downloads = NChatDownloads.instance;
  late StorageReport _report = widget.initial;
  Future<List<CacheFile>>? _files;
  bool _busy = false;
  bool _copies = false;
  Timer? _refresh;
  int _scan = 0;

  @override
  void initState() {
    super.initState();
    LocalMedia.changes.addListener(_changed);
  }

  @override
  void dispose() {
    LocalMedia.changes.removeListener(_changed);
    _refresh?.cancel();
    super.dispose();
  }

  void _changed() {
    _refresh?.cancel();
    _refresh = Timer(const Duration(milliseconds: 600), _reload);
  }

  Future<List<CacheFile>> _resolve(StorageReport report) async {
    final items = report.files
        .where((f) => !f.partial && f.category != CacheCategory.thumbnails)
        .toList();
    if (widget.view == _View.duplicates) {
      final cache = await _downloads.cacheFor(report.uid);
      return cache.duplicates(items);
    }
    items.sort(
      (a, b) => widget.view == _View.largest
          ? b.size.compareTo(a.size)
          : b.modified.compareTo(a.modified),
    );
    return items;
  }

  Future<void> _reload() async {
    if (!mounted || storageOwner != _report.uid) return;
    _refresh?.cancel();
    final scan = ++_scan;
    try {
      final report = await StorageReport.load(_report.uid, _report.room);
      if (!mounted || scan != _scan || storageOwner != _report.uid) return;
      setState(() {
        _report = report;
        _files = null;
      });
    } on FileSystemException catch (error) {
      _error(error, scan);
    } on PlatformException catch (error) {
      _error(error, scan);
    } on HiveError catch (error) {
      _error(error, scan);
    }
  }

  void _error(Object error, int scan) {
    if (!mounted || scan != _scan || storageOwner != _report.uid) return;
    final loc = AppLocalizations.of(context);
    AppNotification.error(novaErrorText(loc, error, fallback: loc.nsStorageLoadFailed));
  }

  Future<void> _delete(List<CacheFile> files) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _confirmFiles(
        context,
        _report,
        files,
        _report.clear,
      );
      if (result != _CleanupResult.cancelled) await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: widget.view.title(loc),
        actions: [
          AppIconButton(
            icon: AppIcons.refresh,
            tooltip: loc.nstoreRefresh,
            onPressed: _busy ? null : _reload,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: ListenableBuilder(
              listenable: _downloads,
              builder: (context, _) {
                if (storageOwner != _report.uid) {
                  return Center(
                    child: NovaFeedback(message: loc.nstoreAccount),
                  );
                }
                return switch (widget.view) {
                  _View.rooms => _rooms(loc),
                  _View.history => _history(loc),
                  _View.transfers => _transfers(loc),
                  _ => _media(loc),
                };
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(
    int count,
    Widget Function(int index) row, {
    String? header,
    String? empty,
    Widget? action,
  }) {
    if (count == 0) {
      return Center(
        child: NovaFeedback(
          message: empty ?? AppLocalizations.of(context).nstoreEmpty,
          icon: widget.view.icon,
        ),
      );
    }
    final start = header == null ? 0 : 1;
    return ListView.builder(
      padding: AppSpacing.cardInsets,
      itemCount: start + count + (action == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (index < start)
          return Padding(
            padding: AppSpacing.cardInsets,
            child: Text(header!, style: AppTypography.bodySub),
          );
        if (index == start + count) return action;
        return row(index - start);
      },
    );
  }

  Widget _rooms(AppLocalizations loc) {
    final rooms = _report.rooms.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return _list(rooms.length, (index) {
      final room = rooms[index];
      return NChatSettingsRow(
        label: _report.names[room.key] ?? loc.nstoreConversation(index + 1),
        icon: AppIcons.bubbleChat,
        value: formatTraffic(context, room.value),
        onTap: () async {
          await NChatRoutes.push<void>(
            context,
            NChatStoragePage(room: room.key),
          );
          await _reload();
        },
      );
    });
  }

  Widget _history(AppLocalizations loc) {
    final entries = _report.history.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    final peak = entries.fold<int>(
      0,
      (n, item) => n > item.value ? n : item.value,
    );
    return _list(entries.length, header: loc.nstoreHistoryNote, (index) {
      final item = entries[index];
      final date = DateTime.fromMillisecondsSinceEpoch(
        item.key * Duration.millisecondsPerDay,
        isUtc: true,
      );
      return Padding(
        padding: AppSpacing.cardInsets,
        child: Column(
          children: [
            NChatSettingsRow(
              label: MaterialLocalizations.of(context).formatMediumDate(date),
              value: formatTraffic(context, item.value),
            ),
            NovaStorageIndicator(
              parts: [
                (item.value, NChatTokens.accent),
                (peak - item.value, AppTokens.layerAlt),
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _transfers(AppLocalizations loc) {
    final tasks = _downloads
        .tasksFor(_report.room)
        .where((t) => t.running || t.paused || t.failed)
        .toList();
    return _list(tasks.length, empty: loc.nstoreNoTransfers, (i) {
      final task = tasks[i];
      return ListenableBuilder(
        listenable: task,
        builder: (context, _) {
          final name = task.record.name.isEmpty
              ? task.record.category.title(loc)
              : task.record.name;
          final value = task.progress;
          return Column(
            children: [
              NChatSettingsRow(
                label: name,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (task.running)
                      AppIconButton(
                        icon: AppIcons.pause,
                        tooltip: loc.nstorePause,
                        onPressed: task.pause,
                      )
                    else
                      AppIconButton(
                        icon: task.failed ? AppIcons.refresh : AppIcons.play,
                        tooltip: task.failed ? loc.retry : loc.nstoreResume,
                        onPressed: () => task.start(),
                      ),
                    AppIconButton(
                      icon: AppIcons.cancel01,
                      tooltip: loc.ncCancel,
                      onPressed: task.cancel,
                    ),
                  ],
                ),
              ),
              if (value != null)
                LinearProgressIndicator(
                  value: value,
                  color: NChatTokens.accent,
                ),
              if (task.failed || task.paused)
                Text(
                  task.failed ? loc.ncmDownloadFailed : loc.nstorePaused,
                  style: AppTypography.bodySub,
                ),
            ],
          );
        },
      );
    });
  }

  Widget _media(AppLocalizations loc) {
    final index = _report.originals;
    if (index == null) return _fileList(loc);
    final order = switch (widget.view) {
      _View.missing => OriginalOrder.missing,
      _View.largest => OriginalOrder.largest,
      _View.duplicates => OriginalOrder.duplicates,
      _ => OriginalOrder.recent,
    };
    final originals = OriginalMediaList(
      index: index,
      names: _report.names,
      order: order,
      active: () => mounted && storageOwner == _report.uid,
      onRefresh: _reload,
    );
    if (widget.view == _View.originals || widget.view == _View.missing) {
      return originals;
    }
    if (index.present.isEmpty) return _fileList(loc);
    if (!_report.files.any((f) => !f.partial && f.category != CacheCategory.thumbnails)) {
      return originals;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NChatSettingsRow(
          icon: AppIcons.folder01,
          label: _copies ? loc.nstoreLocal : loc.nstoreOriginals,
          onTap: _busy ? null : () async {
            final next = await AppBottomSheet.choose<bool>(
              context,
              title: widget.view.title(loc),
              choices: {false: loc.nstoreOriginals, true: loc.nstoreLocal},
              selected: _copies,
            );
            if (mounted && next != null) setState(() => _copies = next);
          },
        ),
        Expanded(child: _copies ? _fileList(loc) : originals),
      ],
    );
  }

  Widget _fileList(AppLocalizations loc) => FutureBuilder<List<CacheFile>>(
    future: _files ??= _resolve(_report),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: NovaErrorState(
            error: snapshot.error!,
            fallback: loc.nsStorageLoadFailed,
            onRetry: _reload,
          ),
        );
      }
      final items = snapshot.data;
      if (items == null || snapshot.connectionState != ConnectionState.done) {
        return const Center(child: AppLoading());
      }
      final duplicates = widget.view == _View.duplicates;
      final copies = duplicates
          ? StorageCleanup(items, _downloads.active)
          : null;
      final busy = _busy;
      return _list(
        items.length,
        header: duplicates ? loc.nstoreDuplicateNote : null,
        empty: duplicates ? loc.nstoreNoDuplicates : null,
        action: copies == null
            ? null
            : _CleanupAction(
                label: loc.nstoreClearCopies,
                bytes: copies.total,
                busy: _busy,
                onTap: busy || copies.total == 0
                    ? null
                    : () => _delete(copies.files),
              ),
        (index) {
          final item = items[index];
          final name = item.record.name.isEmpty
              ? item.category.title(loc)
              : item.record.name;
          final date = MaterialLocalizations.of(context)
              .formatMediumDate(item.modified);
          final room = _report.names[item.record.room];
          return ListTile(
            title: Text(
              name,
              style: AppTypography.bodyStrong,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                if (room != null) room,
                date,
                formatTraffic(context, item.size),
              ].join(' · '),
              style: AppTypography.bodySub,
            ),
            trailing: AppIconButton(
              icon: AppIcons.delete02,
              tooltip: loc.nstoreClear,
              onPressed:
                  busy || item.size == 0 || _downloads.active(item.record.id)
                  ? null
                  : () => _delete([item]),
            ),
          );
        },
      );
    },
  );
}
