part of 'storage_page.dart';

enum OriginalOrder { recent, largest, duplicates, missing }

class OriginalMediaList extends StatefulWidget {
  const OriginalMediaList({
    super.key,
    required this.index,
    required this.names,
    required this.order,
    required this.active,
    required this.onRefresh,
  });

  final OriginalsIndex index;
  final Map<String, String> names;
  final OriginalOrder order;
  final bool Function() active;
  final Future<void> Function() onRefresh;

  @override
  State<OriginalMediaList> createState() => _OriginalMediaListState();
}

class _OriginalMediaListState extends State<OriginalMediaList> {
  final _selection = <String, MediaEntry>{};
  OriginalKind? _kind;
  bool _busy = false;
  late List<MediaEntry> _items;
  bool get _missing => widget.order == OriginalOrder.missing;
  bool get _duplicates => widget.order == OriginalOrder.duplicates;
  bool get _active => mounted && widget.active();

  @override
  void initState() {
    super.initState();
    _sort();
  }

  @override
  void didUpdateWidget(OriginalMediaList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index || oldWidget.order != widget.order) {
      _selection.clear();
      _sort();
    }
  }

  void _sort() {
    final index = widget.index;
    _items = [
      for (final item in _missing ? index.missing : index.present)
        if ((_kind == null || index.kinds[item.id] == _kind) &&
            (!_duplicates || item.messageId.isNotEmpty && index.repeated(item)))
          item,
    ];
    _items.sort((a, b) {
      final order = switch (widget.order) {
        OriginalOrder.largest => b.size.compareTo(a.size),
        OriginalOrder.duplicates => a.checksum.compareTo(b.checksum),
        _ => 0,
      };
      return order != 0 ? order : b.created.compareTo(a.created);
    });
  }

  Future<void> _filter() async {
    final loc = AppLocalizations.of(context);
    final next = await AppBottomSheet.choose<int>(
      context,
      title: loc.ncFilter,
      choices: {
        -1: loc.msgFilterAll,
        for (final kind in OriginalKind.values) kind.index: kind.title(loc),
      },
      selected: _kind?.index ?? -1,
    );
    if (!_active || next == null || next == (_kind?.index ?? -1)) return;
    setState(() {
      _kind = next == -1 ? null : OriginalKind.values[next];
      _selection.clear();
      _sort();
    });
  }

  Future<void> _act(List<MediaEntry> selection) async {
    if (_busy || !_active) return;
    final loc = AppLocalizations.of(context);
    final actions = _OriginalActions(context, widget.index.vault, () => _active);
    setState(() => _busy = true);
    var refresh = true;
    try {
      refresh = _missing
          ? await actions.recover(selection.single)
          : await actions.delete(selection);
    } on HiveError catch (error) {
      if (_active) AppNotification.error(novaErrorText(loc, error, fallback: loc.nsMediaChangeFailed));
    } on IOException catch (error) {
      if (_active) AppNotification.error(novaErrorText(loc, error, fallback: loc.nsMediaChangeFailed));
    } on PlatformException catch (error) {
      if (_active) AppNotification.error(novaErrorText(loc, error, fallback: loc.nsMediaChangeFailed));
    } finally {
      if (_active && refresh) {
        _selection.clear();
        await widget.onRefresh();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!widget.active()) return NovaFeedback(message: loc.nstoreAccount);
    final selected = _selection.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selected)
          Row(
            children: [
              AppIconButton(
                icon: AppIcons.cancel01,
                tooltip: loc.ncCancel,
                onPressed: _busy ? null : () => setState(_selection.clear),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(loc.ncSelected(_selection.length),
                      style: context.appColors.typography.bodyStrong),
                ),
              ),
              AppIconButton(
                icon: AppIcons.delete02,
                tooltip: loc.nstoreDeleteSelected,
                onPressed: _busy
                    ? null
                    : () => _act(_selection.values.toList(growable: false)),
              ),
            ],
          )
        else
          NChatSettingsRow(
            icon: AppIcons.filterHorizontal,
            label: loc.ncFilter,
            value: _kind?.title(loc) ?? loc.msgFilterAll,
            onTap: _busy ? null : _filter,
          ),
        if (_busy && ModalRoute.isCurrentOf(context) == true)
          const LinearProgressIndicator(),
        Expanded(
          child: ListView.builder(
            key: ValueKey((widget.order, _kind)),
            padding: AppSpacing.cardInsets,
            itemCount: 1 + _items.length,
            itemBuilder: (context, i) {
              if (i > 0) return _row(_items[i - 1], loc);
              if (_items.isEmpty) {
                return NovaFeedback(
                  icon: AppIcons.folder01,
                  message: _kind != null || _missing
                      ? loc.nstoreNoMatches
                      : _duplicates ? loc.nstoreNoDuplicates : loc.nstoreNoOriginals,
                );
              }
              return _duplicates
                  ? Padding(
                      padding: AppSpacing.cardInsets,
                      child: Text(loc.nstoreOriginalDuplicates,
                          style: context.appColors.typography.bodySub),
                    )
                  : const SizedBox.shrink();
            },
          ),
        ),
      ],
    );
  }

  Widget _row(MediaEntry item, AppLocalizations loc) {
    final kind = widget.index.kinds[item.id]!;
    final colors = context.appColors;
    final selected = _selection.containsKey(item.id);
    final name = mediaName(ChatMessage.fromMap(item.metadata, item.messageId));
    final room = widget.names[item.room];
    final date = MaterialLocalizations.of(context).formatMediumDate(item.created);
    final pending = item.messageId.isEmpty;
    void toggle() => setState(() {
      if (selected) {
        _selection.remove(item.id);
      } else {
        _selection[item.id] = item;
      }
    });
    return ListTile(
      key: ValueKey(item.id),
      selected: selected,
      selectedTileColor: colors.selected,
      title: Text(
        name.isEmpty ? kind.title(loc) : name,
        style: colors.typography.bodyStrong,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          if (room != null) room,
          date,
          formatTraffic(context, item.size),
          if (pending) loc.reqStatusPending
          else if (item.backedUp) loc.nstoreBackupOk
          else loc.nstoreNoBackup,
          if (!_missing && widget.index.shared(item)) loc.nstoreSharedFile,
        ].join(' · '),
        style: colors.typography.bodySub,
      ),
      trailing: _missing
          ? AppIcon(AppIcons.arrowRight01, color: colors.textSub)
          : Checkbox(
              value: selected,
              activeColor: colors.accent,
              checkColor: colors.onAccent,
              onChanged: _busy || pending ? null : (_) => toggle(),
            ),
      onTap: _busy || pending ? null : _missing ? () => _act([item]) : toggle,
    );
  }
}
