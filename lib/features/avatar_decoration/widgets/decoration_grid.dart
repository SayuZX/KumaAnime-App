import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/controllers/decoration_controller.dart';
import '../models/decoration_model.dart';
import '../models/decoration_product.dart';
import 'decoration_banner.dart';
import 'decoration_card.dart';

class DecorationGrid extends StatefulWidget {
  const DecorationGrid({
    super.key,
    required this.controller,
    required this.items,
    required this.onSelected,
    required this.onFavorite,
    required this.imageUrl,
    required this.name,
    required this.animated,
    this.subtitle,
    this.draftId,
  });

  final DecorationController controller;
  final List<DecorationProduct> items;
  final String imageUrl, name;
  final String? subtitle, draftId;
  final bool animated;
  final ValueChanged<DecorationProduct> onSelected;
  final Future<void> Function(DecorationProduct) onFavorite;

  @override
  State<DecorationGrid> createState() => _DecorationGridState();
}

class _DecorationGridState extends State<DecorationGrid> {
  // Null shows the horizontal shelf. Expanded pages have bounded row counts
  // so that even the largest collection never builds all its thumbnails.
  int? _page;

  @override
  void initState() {
    super.initState();
    if (widget.key is PageStorageKey) {
      _page = PageStorage.maybeOf(context)?.readState(context) as int?;
    }
  }

  void _show(int? page) {
    setState(() => _page = page);
    if (widget.key is PageStorageKey) {
      PageStorage.maybeOf(context)?.writeState(context, page);
    }
  }

  Widget _card(int index, {bool standalone = false}) {
    final item = widget.items[index];
    final status = widget.controller.status(item, draftId: widget.draftId);
    return DecorationCard(
      key: ValueKey(item.id),
      item: item,
      status: status,
      collectionLabel: standalone
          ? [item.collectionTitle, ?widget.subtitle].join(' · ')
          : null,
      name: widget.name,
      imageUrl: widget.imageUrl,
      animated: widget.animated,
      loading: widget.controller.loading && status.kind == 'unknown',
      onPressed: () => widget.onSelected(item),
      onFavorite: () => widget.onFavorite(item),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      const gap = AppSpacing.itemLoose;
      final gutter = AppSpacing.gutter(bounds.maxWidth);
      final available = bounds.maxWidth - 2 * gutter;
      final scaled = MediaQuery.textScalerOf(context).scale(14);
      final first = widget.items.first;
      if (widget.items.length == 1 && first.remote != null) {
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, AppSpacing.xs, gutter, AppSpacing.sm),
          child: _card(0, standalone: true),
        );
      }
      final plates = first.slot == DecorationSlot.nameplate;
      final target = (plates
              ? (available * .82).clamp(210.0, 310.0)
              : (bounds.maxWidth * .4).clamp(132.0, 172.0)) +
          (scaled - 14).clamp(0, 18) * 3;
      final columns = math.max(1, ((available + gap) / (target + gap)).floor());
      final expanded = _page != null;
      final width = expanded
          ? math.min(target * 1.27, (available + gap) / columns - gap)
          : math.min(available, target);
      final count = widget.items.length;
      final perPage = columns * (plates ? 4 : 3);
      final pages = (count / perPage).ceil();
      final page = math.min(_page ?? 0, pages - 1);
      final start = page * perPage;
      final height = DecorationCard.height(context, width, first.slot);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, AppSpacing.sm),
            child: DecorationBanner(
              collection: first.collection,
              title: first.collectionTitle,
              subtitle: widget.subtitle,
              remote: first.remote != null,
              count: count,
              expanded: expanded,
              onTap: () => _show(expanded ? null : 0),
            ),
          ),
          AppAnimatedSize(
            duration: widget.animated ? AppAnimations.normal : Duration.zero,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (var i = start; i < math.min(count, start + perPage); i++)
                          SizedBox(width: width, height: height, child: _card(i)),
                      ],
                    ),
                  )
                : SizedBox(
                    height: height,
                    child: ListView.separated(
                      key: widget.key is PageStorageKey
                          ? const PageStorageKey('shelf')
                          : null,
                      primary: false,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      itemCount: count,
                      separatorBuilder: (_, _) => const SizedBox(width: gap),
                      itemBuilder: (_, index) => SizedBox(width: width, child: _card(index)),
                    ),
                  ),
          ),
          if (expanded && pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIconButton(
                  icon: NovaIcons.chevronLeft,
                  tooltip: MaterialLocalizations.of(context).previousPageTooltip,
                  onPressed: page == 0 ? null : () => _show(page - 1),
                ),
                Text('${page + 1} / $pages', style: context.appColors.typography.bodySub),
                AppIconButton(
                  icon: NovaIcons.chevronRight,
                  tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                  onPressed: page + 1 == pages ? null : () => _show(page + 1),
                ),
              ],
            ),
          const SizedBox(height: AppSpacing.lg),
        ],
      );
    },
  );
}
