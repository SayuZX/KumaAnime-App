import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../cosmetics/controllers/decoration_controller.dart';
import '../models/decoration_product.dart';
import '../models/decoration_model.dart';
import 'decoration_banner.dart';
import 'decoration_card.dart';

class DecorationGrid extends StatefulWidget {
  const DecorationGrid({
    super.key,
    required this.controller,
    required this.collection,
    required this.items,
    required this.onSelected,
    required this.imageUrl,
    required this.name,
    required this.animated,
    this.title,
    this.draftId,
  });

  final DecorationController controller;
  final DecorationCollection collection;
  final List<DecorationProduct> items;
  final String imageUrl, name;
  final String? title, draftId;
  final bool animated;
  final ValueChanged<DecorationProduct> onSelected;

  @override
  State<DecorationGrid> createState() => _DecorationGridState();
}

class _DecorationGridState extends State<DecorationGrid> {
  bool _expanded = false;
  int _page = 0;

  Widget _card(BuildContext context, int index) {
    final item = widget.items[index];
    final status = widget.controller.status(item, draftId: widget.draftId);
    return DecorationCard(
      key: ValueKey(item.id),
      item: item,
      status: status,
      name: widget.name,
      imageUrl: widget.imageUrl,
      animated: widget.animated,
      loading: widget.controller.loading && status.kind == 'unknown',
      onPressed: () => widget.onSelected(item),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final gutter = AppSpacing.gutter(bounds.maxWidth);
      final available = bounds.maxWidth - 2 * gutter;
      final scaled = MediaQuery.textScalerOf(context).scale(14);
      final plates = widget.items.first.slot == DecorationSlot.nameplate;
      final target =
          (plates
              ? (available * .82).clamp(210.0, 310.0)
              : (bounds.maxWidth * .36).clamp(130.0, 166.0)) +
          (scaled - 14).clamp(0, 18) * 3;
      final columns = math.max(1, ((available + 10) / (target + 10)).floor());
      final width = _expanded
          ? math.min(target * 1.27, (available + 10) / columns - 10)
          : math.min(available, target);
      final count = widget.items.length;
      final perPage = columns * (plates ? 4 : 3);
      final pages = (count / perPage).ceil();
      final page = math.min(_page, pages - 1);
      final start = page * perPage;
      final height =
          DecorationCard.height(context, width) -
          (plates ? width * (.94 - 66 / 352) : 0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 14),
            child: DecorationBanner(
              collection: widget.collection,
              title: widget.title,
              artwork: widget.items.first.remote,
              expanded: _expanded,
              onTap: () => setState(() {
                _expanded = !_expanded;
                _page = 0;
              }),
            ),
          ),
          AppAnimatedSize(
            duration: widget.animated ? AppAnimations.normal : Duration.zero,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: SizedBox(
                      width: available,
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (
                            var i = start;
                            i < math.min(count, start + perPage);
                            i++
                          )
                            SizedBox(
                              width: width,
                              height: height,
                              child: _card(context, i),
                            ),
                        ],
                      ),
                    ),
                  )
                : SizedBox(
                    height: height,
                    child: ListView.separated(
                      primary: false,
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      itemCount: widget.items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) =>
                          SizedBox(width: width, child: _card(context, index)),
                    ),
                  ),
          ),
          if (_expanded && pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIconButton(
                  icon: NovaIcons.chevronLeft,
                  tooltip: MaterialLocalizations.of(context)
                      .previousPageTooltip,
                  onPressed: page == 0
                      ? null
                      : () => setState(() => _page = page - 1),
                ),
                Text(
                  '${page + 1} / $pages',
                  style: context.appColors.typography.bodySub,
                ),
                AppIconButton(
                  icon: NovaIcons.chevronRight,
                  tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                  onPressed: page + 1 == pages
                      ? null
                      : () => setState(() => _page = page + 1),
                ),
              ],
            ),
          const SizedBox(height: 22),
        ],
      );
    },
  );
}
