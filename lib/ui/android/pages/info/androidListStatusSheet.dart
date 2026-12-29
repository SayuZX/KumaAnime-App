import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/commons/utils.dart';
import 'package:kumaanime/core/database/handler/syncHandler.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';

class AndroidListStatusSheet {
  static Future<void> show(BuildContext context, InfoProvider provider) {
    final loc = AppLocalizations.of(context);
    return AppBottomSheet.show<void>(
      context,
      title: loc.mlsUpdateProgress,
      heightFactor: 0.7,
      child: _AndroidListStatusSheetBody(provider: provider),
    );
  }
}

const List<String> _statuses = ["PLANNING", "CURRENT", "DROPPED", "COMPLETED"];

class _AndroidListStatusSheetBody extends StatefulWidget {
  final InfoProvider provider;

  const _AndroidListStatusSheetBody({required this.provider});

  @override
  State<_AndroidListStatusSheetBody> createState() => _AndroidListStatusSheetBodyState();
}

class _AndroidListStatusSheetBodyState extends State<_AndroidListStatusSheetBody> {
  late String _initial;
  late String _selected;
  late TextEditingController _progressController;
  bool _markedDelete = false;

  @override
  void initState() {
    super.initState();
    _initial = widget.provider.mediaListStatus?.name ?? 'PLANNING';
    _selected = _initial;
    _progressController = TextEditingController(text: "${widget.provider.trackerProgress}");
  }

  @override
  void dispose() {
    _progressController.dispose();
    super.dispose();
  }

  int get _progress => int.tryParse(_progressController.text) ?? 0;

  int get _maxEpisodes => widget.provider.data.episodes ?? 9999;

  void _step(int delta) {
    final next = (_progress + delta).clamp(0, _maxEpisodes);
    setState(() {
      _progressController.text = "$next";
      if (next >= _maxEpisodes && _maxEpisodes > 0) _selected = "COMPLETED";
    });
  }

  void _save() {
    final loc = AppLocalizations.of(context);
    final provider = widget.provider;
    if (_markedDelete) {
      SyncHandler().deleteAnimeEntry(id: provider.data.listId ?? provider.id, otherIds: provider.altDatabases).then((val) {
        provider.refreshListStatus(null, 0);
      });
      AppNotification.success(loc.mlsEntryDeleted);
      Navigator.of(context).pop();
      return;
    }
    final progress = _progress;
    SyncHandler()
        .mutateAnimeList(
      id: provider.id,
      status: assignItemEnum(_selected),
      previousStatus: assignItemEnum(_initial),
      progress: progress,
      otherIds: provider.altDatabases,
    )
        .then((value) {
      provider.refreshListStatus(_selected, progress);
      AppNotification.success(loc.mlsListUpdated);
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(loc.mlsStatus, style: palette.typography.subtitle),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final status in _statuses)
              FluentChip(
                label: switch (status) {
                  'CURRENT' => loc.listsNavWatching,
                  'PLANNING' => loc.listsNavPlanned,
                  'DROPPED' => loc.listsNavDropped,
                  'COMPLETED' => loc.listsNavCompleted,
                  _ => status,
                },
                enabled: !_markedDelete,
                selected: _selected == status,
                onTap: () => setState(() => _selected = status),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(loc.mlsProgress, style: palette.typography.subtitle),
            if (widget.provider.data.episodes != null)
              Text(loc.mlsOfCount(_maxEpisodes), style: palette.typography.bodySub),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(children: [
          AppIconButton(
            icon: AppIcons.minusSign,
            size: 48,
            tooltip: '−1 · ${loc.mlsProgress}',
            tonal: true,
            onPressed: _markedDelete ? null : () => _step(-1),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: TextField(
              controller: _progressController,
              enabled: !_markedDelete,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.center,
              style: palette.typography.bodyStrong,
              decoration: InputDecoration(
                hintText: loc.mlsProgress,
                filled: true,
                fillColor: palette.layer,
                contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (value) {
                final parsed = int.tryParse(value) ?? 0;
                if (parsed >= _maxEpisodes && _maxEpisodes > 0) {
                  setState(() => _selected = 'COMPLETED');
                }
              },
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          AppIconButton(
            icon: AppIcons.add01,
            size: 48,
            tooltip: '+1 · ${loc.mlsProgress}',
            tonal: true,
            onPressed: _markedDelete ? null : () => _step(1),
          ),
        ]),
        const SizedBox(height: 20),
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: [
            FluentSwitchTile(
              icon: AppIcons.delete02,
              title: loc.mlsRemoved,
              value: _markedDelete,
              onChanged: (val) => setState(() => _markedDelete = val),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: AppButton.secondary(
                label: loc.mlsCancel,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AppButton.primary(
                label: loc.mlsSave,
                onPressed: _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
