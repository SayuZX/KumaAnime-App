import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/continueBoxes.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/episodeGrid.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/sourceBoxes.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';

class WatchSection extends StatelessWidget {
  final InfoProvider provider;
  final Size size;
  final int splitWidth;
  const WatchSection({super.key, required this.provider, required this.size, required this.splitWidth});

  @override
  Widget build(BuildContext context) {
    final sources = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SourceSideWidget(provider: provider),
      ContinueWatchingSideBox(provider: provider),
    ]);
    final episodes = buildEpisodesContainer(context);
    if (size.width >= splitWidth) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: episodes),
        const SizedBox(width: 24),
        SizedBox(width: 320, child: sources),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SourceBodyWidget(provider: provider),
      const SizedBox(height: 24),
      episodes,
    ]);
  }

  Widget buildEpisodesContainer(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final pages = provider.visibleEpList;
    final index = provider.currentPageIndex;
    final ready = provider.foundName != null && !provider.epSearcherror;
    final empty = !ready || index < 0 || index >= pages.length || pages[index].isEmpty;
    final modes = [loc.wsListView, loc.wsGridView, loc.wsCompactGrid];
    const icons = [Icons.view_list_rounded, Icons.grid_view_rounded, Icons.grid_on_rounded];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(loc.wsEpisodes, style: palette.typography.title),
      const SizedBox(height: 12),
      if (ready)
        Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (!empty && pages.length > 1)
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: loc.wsPreviousPage,
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: index == 0 ? null : () => provider.currentPageIndex = index - 1,
              ),
              PopupMenuButton<int>(
                tooltip: loc.wsSelectEpisodeRange,
                color: palette.sheet,
                initialValue: index,
                onSelected: (i) => provider.currentPageIndex = i,
                itemBuilder: (context) => [
                  for (var i = 0; i < pages.length; i++)
                    PopupMenuItem(value: i, child: Text(_range(i), style: palette.typography.body)),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(_range(index), style: palette.typography.bodyStrong),
                    Icon(Icons.expand_more, color: palette.textSub),
                  ]),
                ),
              ),
              IconButton(
                tooltip: loc.wsNextPage,
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: index + 1 >= pages.length ? null : () => provider.currentPageIndex = index + 1,
              ),
            ]),
          Wrap(spacing: 8, children: [
            for (final dub in const [false, true])
              Tooltip(
                message: dub ? loc.wsPreferDubs : loc.wsPreferSubs,
                child: FluentChip(
                  label: dub ? loc.wsDub : loc.wsSub,
                  selected: provider.preferDubs == dub,
                  onTap: () => provider.preferDubs = dub,
                ),
              ),
          ]),
          Wrap(children: [
            for (var mode = 0; mode < icons.length; mode++)
              IconButton(
                tooltip: modes[mode],
                isSelected: provider.viewMode == mode,
                style: IconButton.styleFrom(
                  backgroundColor: provider.viewMode == mode ? palette.accent : Colors.transparent,
                  foregroundColor: provider.viewMode == mode ? palette.onAccent : palette.textSub,
                ),
                icon: Icon(icons[mode], size: 20),
                onPressed: () => provider.viewMode = mode,
              ),
          ]),
        ]),
      const SizedBox(height: 16),
      if (!ready && !provider.epSearcherror)
        const SizedBox(height: 400, child: EpisodeGridSkeleton())
      else if (empty) ...[
        Text(loc.wsNoEpisodesFound, style: palette.typography.bodyStrong),
        const SizedBox(height: 4),
        Text(loc.wsTryChangingSource, style: palette.typography.bodySub),
      ] else
        InfoPageEpisodeGrid(provider: provider, size: size),
    ]);
  }

  String _range(int index) {
    final page = provider.visibleEpList[index];
    return '${page.first['realIndex'] + 1}–${page.last['realIndex'] + 1}';
  }
}
