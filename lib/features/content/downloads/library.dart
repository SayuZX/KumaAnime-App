import 'dart:async';
import 'dart:io';

import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/controls.dart'
    show formatTraffic, NovaStorageIndicator;
import 'package:kumaanime/features/nchat/settings/storage/data_page.dart'
    show NChatDataPage;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../browse/catalog.dart' show selectUnits;
import '../browse/presentation.dart';
import '../content.dart' show ContentSource, ContentKind;
import '../playback/playback.dart' show NovaPlaybackPage;
import '../reader/reader.dart' show NovaReaderPage;
import 'manager.dart';
import 'permission.dart';
import 'queue.dart';
import 'storage.dart';

part 'row.dart';

class NovaDownloadStorageTile extends StatelessWidget {
  const NovaDownloadStorageTile({super.key});
  @override
  Widget build(BuildContext context) {
    final manager = ContentDownloads.instance;
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final queue = manager.queue;
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: NovaSettingsCard(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.md,
            ),
            onTap: () => openBrowsePage(context, const NovaDownloadsPage()),
            child: Row(
              children: [
                AppIcon(AppIcons.download01, color: context.appColors.accent),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(loc.offlineLibrary, style: AppTypography.bodyStrong),
                      if (manager.failed)
                        Text(loc.offlineStorage, style: AppTypography.bodySub)
                      else if (queue != null)
                        _Usage(queue: queue, compact: true),
                    ],
                  ),
                ),
                const AppIcon(AppIcons.arrowRight01),
              ],
            ),
          ),
        );
      },
    );
  }
}

class NovaDownloadsPage extends StatefulWidget {
  const NovaDownloadsPage({super.key});
  @override
  State<NovaDownloadsPage> createState() => _NovaDownloadsPageState();
}

class _NovaDownloadsPageState extends State<NovaDownloadsPage> {
  final manager = ContentDownloads.instance;

  @override
  void initState() {
    super.initState();
    manager.start();
    unawaited(manager.queue?.refreshSpace());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final padding = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final queue = manager.queue;
        final failed = manager.failed || manager.unavailable;
        return Scaffold(
          backgroundColor: context.appColors.background,
          appBar: FluentAppBar(
            title: loc.offlineLibrary,
            actions: [
              if (queue != null && !failed)
                AppIconButton(
                  icon: AppIcons.settings01,
                  tooltip: loc.offlineSettings,
                  onPressed: () => AppBottomSheet.show<void>(
                    context,
                    title: loc.offlineSettings,
                    child: _Options(queue: queue),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: failed
                    ? Center(
                        child: TextButton(
                          onPressed: manager.retry,
                          child: Text('${loc.offlineStorage} · ${loc.retry}'),
                        ),
                      )
                    : queue == null
                    ? const Center(child: AppLoading())
                    : _list(queue, padding, loc),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _list(DownloadQueue queue, double padding, AppLocalizations loc) {
    final pending = <DownloadEntry>[], saved = <DownloadEntry>[];
    for (final entry in queue.entries) {
      (entry.saved ? saved : pending).add(entry);
    }
    saved.sort((a, b) => b.updated.compareTo(a.updated));
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            padding,
            AppSpacing.md,
            padding,
            AppSpacing.sm,
          ),
          sliver: SliverToBoxAdapter(
            child: NovaCard(
              variant: NovaCardVariant.settings,
              child: _Usage(queue: queue),
            ),
          ),
        ),
        if (saved.isEmpty && pending.isEmpty)
          SliverPadding(
            padding: EdgeInsets.all(padding),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: [
                  const SizedBox(height: AppSpacing.sectionGap),
                  AppIcon(
                    AppIcons.download01,
                    size: AppIconSize.illustration,
                    color: context.appColors.textSub,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    loc.dlNoCompleted,
                    style: AppTypography.subtitle,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    loc.offlineEmpty,
                    style: AppTypography.bodySub,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        if (pending.isNotEmpty)
          ..._section(
            queue,
            pending,
            loc.offlinePending(pending.length),
            padding,
          ),
        if (saved.isNotEmpty)
          ..._section(
            queue,
            saved,
            loc.offlineSaved(saved.length),
            padding,
            trailing: AppIconButton(
              icon: AppIcons.delete02,
              tooltip: loc.offlineClear,
              onPressed: () => _confirm(context, queue, saved, all: true),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxxl)),
      ],
    );
  }

  List<Widget> _section(
    DownloadQueue queue,
    List<DownloadEntry> group,
    String title,
    double padding, {
    Widget? trailing,
  }) => [
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: padding),
      sliver: SliverToBoxAdapter(
        child: BrowseHeading(title, trailing: trailing),
      ),
    ),
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: padding),
      sliver: SliverList.builder(
        itemCount: group.length,
        itemBuilder: (context, i) => _DownloadRow(
          key: ValueKey(group[i]),
          queue: queue,
          entry: group[i],
        ),
      ),
    ),
  ];
}

class _Usage extends StatelessWidget {
  const _Usage({required this.queue, this.compact = false});
  final DownloadQueue queue;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final free = queue.free;
    return ValueListenableBuilder<int>(
      valueListenable: queue.usedBytes,
      builder: (context, used, _) {
        final size = loc.offlineUsed(formatTraffic(context, used));
        if (compact) return Text(size, style: AppTypography.bodySub);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(size, style: AppTypography.subtitle),
            if (free != null) ...[
              const SizedBox(height: AppSpacing.sm),
              NovaStorageIndicator(
                parts: [
                  (used, context.appColors.accent),
                  (free, context.appColors.layerAlt),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                loc.nstoreFree(formatTraffic(context, free)),
                style: AppTypography.bodySub,
              ),
            ],
            if (queue.wifiOnly)
              Text(loc.offlineWifi, style: AppTypography.bodyStrong),
          ],
        );
      },
    );
  }
}

class _Options extends StatelessWidget {
  const _Options({required this.queue});
  final DownloadQueue queue;
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final manager = ContentDownloads.instance;
    final number = NumberFormat.decimalPattern(loc.localeName);
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        if (queue != manager.queue) return Text(loc.offlineStorage);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (Platform.isAndroid || Platform.isIOS)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(loc.offlineWifi, style: AppTypography.bodyStrong),
                value: queue.wifiOnly,
                onChanged: (yes) => queue.configure(wifi: yes),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.offlineLimit, style: AppTypography.bodyStrong),
              trailing: Text(
                number.format(queue.limit),
                style: AppTypography.body,
              ),
              onTap: () async {
                final next = await AppBottomSheet.choose<int>(
                  context,
                  title: loc.offlineLimit,
                  selected: queue.limit,
                  choices: {for (var i = 1; i <= 4; i++) i: number.format(i)},
                );
                if (next != null && manager.queue == queue)
                  await queue.configure(slots: next);
              },
            ),
            if (SocialService.instance.memberUid != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(loc.nstoreData, style: AppTypography.bodyStrong),
                trailing: const AppIcon(AppIcons.arrowRight01),
                onTap: () => openBrowsePage(context, const NChatDataPage()),
              ),
            Text(loc.offlinePolicy, style: AppTypography.bodySub),
          ],
        );
      },
    );
  }
}

Future<void> _confirm(
  BuildContext context,
  DownloadQueue queue,
  List<DownloadEntry> entries, {
  bool all = false,
}) async {
  final loc = AppLocalizations.of(context);
  final saved = all || entries.first.saved;
  final title = all
      ? loc.offlineClear
      : saved
      ? loc.offlineDelete
      : loc.offlineCancel;
  final size = formatTraffic(
    context,
    entries.fold<int>(0, (sum, entry) => sum + entry.bytes),
  );
  final confirm = await AppDialog.confirm(
    context,
    title: title,
    body: loc.offlineDeleteSize(size),
    confirmLabel: saved ? loc.dlDelete : loc.dlCancel,
    cancelLabel: loc.offlineHold,
    danger: true,
  );
  if (!confirm) return;
  for (final entry in entries) {
    if (queue != ContentDownloads.instance.queue) return;
    if (entry.saved == saved) await queue.remove(entry);
  }
}
