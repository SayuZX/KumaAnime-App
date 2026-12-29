import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/storage/controls.dart'
    show formatTraffic;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../browse/catalog.dart' show selectUnits;
import '../browse/presentation.dart';
import '../content.dart';
import 'library.dart';
import 'manager.dart';
import 'permission.dart';
import 'queue.dart';
import 'transfer.dart';

class NovaDownloadCard extends StatelessWidget {
  const NovaDownloadCard({super.key, required this.item, required this.units});
  final ContentItem item;
  final List<ContentUnit> units;

  @override
  Widget build(BuildContext context) {
    final manager = ContentDownloads.instance;
    final candidates = units
        .where(
          (u) =>
              u.downloadable ||
              !item.readable && u.sources.any((s) => s.downloadable),
        )
        .toList(growable: false);
    if (candidates.isEmpty) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final queue = manager.queue;
        final eligible = candidates
            .where((u) => queue?.find(item.id, u.id) == null)
            .toList(growable: false);
        final count = candidates.length - eligible.length;
        final ready = queue != null && !manager.failed;
        final add = ready && eligible.isNotEmpty;
        void showLibrary() =>
            openBrowsePage(context, const NovaDownloadsPage());
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: NovaCard(
            variant: NovaCardVariant.media,
            onTap: add ? () => _choose(context, queue, eligible) : showLibrary,
            child: Row(
              children: [
                AppIcon(
                  add ? AppIcons.download01 : AppIcons.checkList,
                  color: context.appColors.accent,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        add ? loc.offlineSave : loc.offlineLibrary,
                        style: AppTypography.bodyStrong,
                      ),
                      Text(
                        !ready
                            ? (manager.failed
                                  ? loc.offlineStorage
                                  : loc.dlTitle)
                            : item.kind == ContentKind.movie
                            ? item.title
                            : item.readable
                            ? loc.cbChapterCount(candidates.length)
                            : loc.cbEpisodeCount(candidates.length),
                        style: AppTypography.bodySub,
                      ),
                    ],
                  ),
                ),
                if (count > 0 && add)
                  AppIconButton(
                    icon: AppIcons.checkList,
                    tooltip: loc.offlineLibrary,
                    onPressed: showLibrary,
                  )
                else
                  const AppIcon(AppIcons.arrowRight01),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _choose(
    BuildContext context,
    DownloadQueue queue,
    List<ContentUnit> eligible,
  ) async {
    final loc = AppLocalizations.of(context);
    final selected = eligible.length == 1
        ? eligible
        : await AppBottomSheet.show<List<ContentUnit>>(
            context,
            title: item.title,
            scrollable: false,
            child: _UnitPicker(item: item, units: selectUnits(eligible)),
          );
    if (selected == null ||
        selected.isEmpty ||
        !context.mounted ||
        queue != ContentDownloads.instance.queue)
      return;
    ContentSource? quality;
    if (!item.readable) {
      quality = await AppBottomSheet.show<ContentSource>(
        context,
        title: loc.offlineQuality,
        child: _QualityPicker(
          item: item,
          unit: selected.first,
          batch: selected.length > 1,
          queue: queue,
        ),
      );
      if (quality == null ||
          !context.mounted ||
          queue != ContentDownloads.instance.queue)
        return;
    }
    final count = await queue.enqueue(
      item,
      selected,
      height: quality?.height,
      sourceId: selected.length == 1 && quality != null && quality.id.isNotEmpty
          ? quality.id
          : null,
    );
    if (!context.mounted || queue != ContentDownloads.instance.queue) return;
    if (queue.storageError) {
      AppNotification.error(loc.offlineStorage);
      return;
    }
    AppNotification.info(
      count == 0 ? loc.offlineLibrary : loc.offlineAdded(count),
      actionLabel: loc.dlOpen,
      onAction: () {
        if (context.mounted) openBrowsePage(context, const NovaDownloadsPage());
      },
    );
  }
}

class _UnitPicker extends StatefulWidget {
  const _UnitPicker({required this.item, required this.units});
  final ContentItem item;
  final List<ContentUnit> units;
  @override
  State<_UnitPicker> createState() => _UnitPickerState();
}

class _UnitPickerState extends State<_UnitPicker> {
  final _selection = <String>{};
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final all = _selection.length == widget.units.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(loc.offlineSelectAll, style: AppTypography.bodyStrong),
          value: all,
          onChanged: (yes) => setState(() {
            if (yes == true) {
              _selection.addAll(widget.units.map((u) => u.id));
            } else {
              _selection.clear();
            }
          }),
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: widget.units.length,
            itemBuilder: (context, i) {
              final unit = widget.units[i];
              final title = loc.unitTitle(unit, widget.item.readable);
              return CheckboxListTile(
                key: ValueKey(unit.id),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  [
                    if (unit.season > 0) loc.cbSeasonNumber(unit.season),
                    title,
                  ].join(' · '),
                  style: AppTypography.bodyStrong,
                ),
                subtitle: unit.title.isNotEmpty && unit.title != title
                    ? Text(unit.title, style: AppTypography.bodySub)
                    : null,
                value: _selection.contains(unit.id),
                onChanged: (yes) => setState(() {
                  if (yes == true) {
                    _selection.add(unit.id);
                  } else {
                    _selection.remove(unit.id);
                  }
                }),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton.primary(
          expand: true,
          label: loc.offlineSelected(_selection.length),
          onPressed: _selection.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  widget.units
                      .where((u) => _selection.contains(u.id))
                      .toList(growable: false),
                ),
        ),
      ],
    );
  }
}

class _QualityPicker extends StatefulWidget {
  const _QualityPicker({
    required this.item,
    required this.unit,
    required this.batch,
    required this.queue,
  });
  final ContentItem item;
  final ContentUnit unit;
  final DownloadQueue queue;
  final bool batch;
  @override
  State<_QualityPicker> createState() => _QualityPickerState();
}

class _QualityPickerState extends State<_QualityPicker> {
  final _cancel = Completer<void>();
  late Future<ContentUnit> _resolution;
  http.Client? _client;
  final _sizes = <String, int>{};

  @override
  void initState() {
    super.initState();
    _resolution = _resolve();
  }

  @override
  void dispose() {
    _cancel.complete();
    _client?.close();
    super.dispose();
  }

  Future<ContentUnit> _resolve() async {
    final unit = await ContentRepository.instance.resolve(
      widget.item.id,
      widget.unit.id,
      abortTrigger: _cancel.future,
    );
    DownloadPlan.resolve(
      widget.item,
      unit,
      unitId: widget.unit.id,
      now: DateTime.now(),
    );
    if (mounted) unawaited(_estimate(unit));
    return unit;
  }

  Future<void> _estimate(ContentUnit unit) async {
    for (final source in downloadSources(widget.item, unit, DateTime.now())) {
      if (!mounted ||
          widget.queue.waiting != null ||
          widget.queue != ContentDownloads.instance.queue)
        return;
      if (source.bytes > 0 || _sizes.containsKey(source.url)) continue;
      final bytes = await estimateVideo(
        _client ??= downloadClient(),
        Uri.parse(source.url),
      );
      if (mounted && bytes != null && bytes > 0)
        setState(() => _sizes[source.url] = bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FutureBuilder<ContentUnit>(
      future: _resolution,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: AppSpacing.cardInsetsRoomy,
            child: Center(child: AppLoading()),
          );
        }
        final unit = snapshot.data;
        if (unit == null) {
          final rights = snapshot.error == DownloadProblem.rights;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                rights ? loc.offlineRights : loc.offlineUnavailable,
                style: AppTypography.body,
              ),
              if (!rights)
                TextButton(
                  onPressed: () => setState(() => _resolution = _resolve()),
                  child: Text(loc.retry),
                ),
            ],
          );
        }
        final choices = downloadSources(widget.item, unit, DateTime.now());
        if (choices.isEmpty) return Text(loc.offlineRights);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.batch)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  loc.offlineQualityNote,
                  style: AppTypography.bodySub,
                ),
              ),
            for (final source in choices) _option(context, source),
            if (widget.queue.free case final free?)
              Text(
                loc.nstoreFree(formatTraffic(context, free)),
                style: AppTypography.bodySub,
              ),
            if (widget.queue.waiting == DownloadWait.wifi)
              Text(loc.offlineWaitWifi, style: AppTypography.bodyStrong),
          ],
        );
      },
    );
  }

  Widget _option(BuildContext context, ContentSource source) {
    final loc = AppLocalizations.of(context);
    final size = source.bytes > 0 ? source.bytes : _sizes[source.url];
    final space = widget.queue.free;
    final fits = space == null || size == null || size <= space;
    final height = NumberFormat('0', loc.localeName).format(source.height);
    final quality = source.label.isNotEmpty
        ? source.label
        : source.height > 0
        ? '${height}p'
        : loc.offlineProviderQuality;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: fits,
      title: Text(quality, style: AppTypography.bodyStrong),
      subtitle: Text(
        [
          source.format.toUpperCase(),
          if (size != null) formatTraffic(context, size),
          if (!fits) loc.offlineSpace,
        ].join(' · '),
      ),
      trailing: const AppIcon(AppIcons.download01),
      onTap: fits ? () => Navigator.pop(context, source) : null,
    );
  }
}
