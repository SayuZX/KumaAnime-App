import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:material_ui/material_ui.dart';

import 'media_index.dart';

Object mediaCategoryIcon(SpaceMediaTab tab) => switch (tab) {
  SpaceMediaTab.visuals || SpaceMediaTab.photos => AppIcons.image01,
  SpaceMediaTab.videos => AppIcons.video01,
  SpaceMediaTab.files => AppIcons.file01,
  SpaceMediaTab.links => AppIcons.globe,
  SpaceMediaTab.audio => AppIcons.headphones,
  SpaceMediaTab.voice => AppIcons.mic01,
  SpaceMediaTab.gifs => AppIcons.gif01,
  SpaceMediaTab.shared => AppIcons.share01,
};

class NovaMediaCategories extends StatelessWidget {
  const NovaMediaCategories({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final SpaceMediaTab selected;
  final ValueChanged<SpaceMediaTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FluentSegmented<SpaceMediaTab>(
      values: SpaceMediaTab.values,
      selected: selected,
      pill: true,
      labelOf: (tab) => tab.label(loc),
      onChanged: onChanged,
      margin: EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
        vertical: AppSpacing.sm,
      ),
    );
  }
}

class NovaMediaSearch extends StatelessWidget {
  const NovaMediaSearch({
    super.key,
    required this.controller,
    required this.links,
    required this.sort,
    required this.options,
    required this.onSort,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool links;
  final MediaSort sort;
  final List<NChatMenuEntry> Function() options;
  final VoidCallback onSort;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final sorted = sort != MediaSort.newest;
    final sortLabel = switch (sort) {
      MediaSort.newest => loc.ncmNewest,
      MediaSort.oldest => loc.ncmOldest,
      MediaSort.name => loc.ncmName,
      MediaSort.size => loc.ncmSize,
    };
    final hint = links ? loc.ncmSearchLinks : loc.ncmSearch;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(gutter, 0, gutter, AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final em = MediaQuery.textScalerOf(context).scale(14);
                final short =
                    box.maxWidth < 2 * AppSpacing.touchTarget + 14 * em;
                return Semantics(
                  label: short ? hint : null,
                  child: AppSearchField(
                    controller: controller,
                    compact: true,
                    hint: short ? loc.ncSearchTitle : hint,
                    margin: EdgeInsets.zero,
                    onChanged: onChanged,
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          AppIconButton(
            icon: AppIcons.sortByDown01,
            tooltip: '${loc.ncmSort} · $sortLabel',
            isSelected: sorted,
            tonal: sorted,
            onPressed: onSort,
          ),
          NChatOverflowMenuButton(
            icon: AppIcons.filterHorizontal,
            tooltip: loc.ncmFilter,
            size: AppSpacing.touchTarget,
            entriesBuilder: options,
          ),
        ],
      ),
    );
  }
}
