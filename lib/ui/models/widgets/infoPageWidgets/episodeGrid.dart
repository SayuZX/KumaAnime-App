import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/widgets/ContextMenu.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/continueBoxes.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';

class InfoPageEpisodeGrid extends StatelessWidget {
  final Size size;
  final InfoProvider provider;
  const InfoPageEpisodeGrid({super.key, required this.provider, required this.size});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final page = provider.visibleEpList[provider.currentPageIndex];
    final mode = provider.viewMode;
    final scale = MediaQuery.textScalerOf(context);
    return GridView.builder(
      shrinkWrap: true,
      primary: false,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: page.length,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: switch (mode) { 0 => 360, 1 => 224, _ => scale.scale(48) + 48 },
        mainAxisExtent: switch (mode) { 0 => 104 + scale.scale(48), 1 => 104 + scale.scale(28), _ => 32 + scale.scale(20) },
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemBuilder: (context, index) {
        final entry = page[index];
        final realIndex = entry['realIndex'] as int;
        final ep = entry['epLink'] as EpisodeDetails;
        final number = realIndex + 1;
        final watched = number <= provider.watched;
        final last = number == provider.watched;
        void play() => showEpisodeServers(context, provider, realIndex, ServerSheetType.watch);
        void download() => showEpisodeServers(context, provider, realIndex, ServerSheetType.download);
        return ContextMenu(
          menuItems: [
            FluentMenuEntry(icon: Icons.play_arrow_rounded, label: loc.imWatchNow, onTap: play),
            FluentMenuEntry(icon: Icons.download_rounded, label: loc.usDownload, onTap: download),
          ],
          child: mode == 2
              ? EpisodeButton(number: number, watched: watched, selected: last, onPressed: play)
              : _tile(context, loc, ep, number, watched, last, play, download),
        );
      },
    );
  }

  Widget _tile(BuildContext context, AppLocalizations loc, EpisodeDetails episode, int number,
      bool watched, bool last, VoidCallback play, VoidCallback download) {
        final palette = context.appColors;
    final progress = provider.episodeFraction(number);
    final title = episode.episodeTitle?.trim() ?? '';
    final label = title.isEmpty || provider.viewMode == 1 ? loc.tcEpisodeNumber(number) : '$number. $title';
    final status = [
      if (last) loc.adLastWatched else if (watched) loc.langWatched,
      if (episode.isFiller == true) loc.adFiller,
      if (episode.hasDub == true) loc.imDub,
    ];
    return Semantics(
      button: true,
      child: AppCard(
        onTap: play,
        border: false,
        radius: AppRadius.md,
        child: Stack(fit: StackFit.expand, children: [
          FluentPoster(url: episode.thumbnail ?? provider.data.banner ?? provider.data.cover,
              width: provider.viewMode == 1 ? 224 : 360, radius: 0),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black26, Colors.black54, Colors.black87],
            stops: [0, .48, 1],
          ))),
          PositionedDirectional(
            top: 4,
            end: 4,
            child: IconButton(
              tooltip: loc.adDownloadEpisode,
              onPressed: download,
              style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
              icon: const Icon(Icons.download_rounded, size: 20),
            ),
          ),
          PositionedDirectional(
            top: 12,
            start: 12,
            child: Icon(watched ? Icons.check_circle_rounded : Icons.play_circle_fill_rounded,
                color: Colors.white, size: 26, shadows: const [Shadow(blurRadius: 8)]),
          ),
          PositionedDirectional(
            bottom: 12,
            start: 12,
            end: 12,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong.copyWith(color: Colors.white)),
              if (status.isNotEmpty)
                Text(status.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: palette.typography.caption.copyWith(color: Colors.white)),
            ]),
          ),
          if (progress > 0) Align(alignment: Alignment.bottomCenter, child: FluentProgressBar(value: progress)),
        ]),
      ),
    );
  }
}
