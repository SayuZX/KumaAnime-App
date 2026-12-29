import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/cards/historyPoster.dart';
import 'package:kumaanime/ui/pages/search.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, this.isTab = false}) : _android = false;
  const HistoryPage.android({super.key}) : _android = true, isTab = true;

  final bool isTab;
  final bool _android;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage>
    with AutomaticKeepAliveClientMixin {
  List<WatchHistoryEntry>? _items;
  int _generation = 0;
  bool _error = false;
  late bool _list =
      widget._android || currentUserSettings?.listLayout == 'list';
  final _filter = ValueNotifier<String>('');

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WatchHistory.instance.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    WatchHistory.instance.revision.removeListener(_load);
    _filter.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    if (_error) setState(() => _error = false);
    try {
      final items = await WatchHistory.instance.recent();
      if (!mounted || generation != _generation) return;
      if (items.isEmpty) _filter.value = '';
      setState(() => _items = items);
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _error = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    super.build(context);
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final items = _items;
    final content = Column(
      children: [
        if (!widget.isTab)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                header: true,
                child: Text(loc.libHistory, style: palette.typography.title),
              ),
            ),
          ),
        if (items != null && items.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              widget._android ? 4 : 12,
              gutter,
              12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: AppSearchField(
                    hint: '${loc.libHistory}  ·  ${items.length}',
                    margin: EdgeInsets.zero,
                    debounce: const Duration(milliseconds: 120),
                    onChanged: (value) =>
                        _filter.value = value.trim().toLowerCase(),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppIconButton(
                  icon: _list ? AppIcons.grid : AppIcons.listView,
                  tooltip: _list ? loc.wsGridView : loc.wsListView,
                  size: 48,
                  tonal: true,
                  onPressed: () => setState(() => _list = !_list),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            color: palette.accent,
            backgroundColor: palette.layer,
            child: ValueListenableBuilder<String>(
              valueListenable: _filter,
              builder: (context, query, _) {
                if (_error && (items == null || items.isEmpty)) {
                  return AndroidStateView.offline(
                    onAction: _load,
                    compact: true,
                    scrollable: true,
                  );
                }
                if (items != null && items.isEmpty) {
                  return AndroidStateView.empty(
                    title: loc.libHistory,
                    body: loc.libEmpty,
                    compact: true,
                    scrollable: true,
                    actionLabel: loc.searchTitle,
                    onAction: () async {
                      if (widget._android) {
                        await AndroidRoutes.push(
                          context,
                          const Search.android(),
                        );
                      } else {
                        await Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const Search()),
                        );
                      }
                    },
                  );
                }
                final visible = query.isEmpty
                    ? items
                    : items
                          ?.where(
                            (item) => item.title.toLowerCase().contains(query),
                          )
                          .toList(growable: false);
                return AppSwap(
                  child: visible != null && visible.isEmpty
                      ? const AndroidStateView(
                          key: ValueKey('none'),
                          kind: AndroidStateKind.noResults,
                          compact: true,
                          scrollable: true,
                        )
                      : _history(context, visible, gutter),
                );
              },
            ),
          ),
        ),
      ],
    );
    if (widget._android) return content;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(top: !widget.isTab, bottom: false, child: content),
    );
  }

  Widget _history(
    BuildContext context,
    List<WatchHistoryEntry>? items,
    double gutter,
  ) {
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        (widget._android
            ? AndroidNavBar.height + 100
            : widget.isTab
            ? 40
            : 170);
    final inset = EdgeInsets.fromLTRB(gutter, 4, gutter, bottom);
    final scroll = _list
        ? Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: inset,
                itemCount: items?.length ?? 6,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: AppSpacing.md),
                itemBuilder: (context, index) {
                  if (items == null) return const ShimmerBox(height: 100);
                  final item = items[index];
                  return _HistoryRow(
                    item: item,
                    onDelete: () => removeHistoryItem(context, item),
                    onTap: item.id > 0 || item.sourceKey != null
                        ? () => openHistoryItem(context, item)
                        : null,
                  );
                },
              ),
            ),
          )
        : GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: inset,
            gridDelegate: CatalogGrid(
              context,
              compact: currentUserSettings?.listLayout == 'compact',
            ),
            itemCount: items?.length ?? 12,
            itemBuilder: (context, index) {
              if (items == null) return const CatalogPosterSkeleton();
              return HistoryPoster(item: items[index]);
            },
          );
    return KeyedSubtree(
      key: ValueKey((_list, items == null)),
      child: items == null ? KumaShimmer(child: scroll) : scroll,
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.item,
    required this.onTap,
    required this.onDelete,
  });
  final WatchHistoryEntry item;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final progress = item.progress;
    return AppAnimatedCard(
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: [
          FluentPoster(
            url: item.coverImage,
            width: 56,
            height: 84,
            radius: AppRadius.md,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  historyLabel(loc, item),
                  style: palette.typography.caption,
                ),
                if (progress != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  FluentProgressBar(
                    value: progress,
                    color: progress >= 1 ? palette.success : palette.accent,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppIconButton(
            icon: AppIcons.delete02,
            tooltip: loc.dlDelete,
            size: 48,
            iconSize: AppIconSize.md,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
