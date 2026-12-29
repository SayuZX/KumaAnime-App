import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/genres/androidGenresPage.dart';
import 'package:kumaanime/ui/android/pages/info/androidListStatusSheet.dart';
import 'package:kumaanime/ui/android/pages/info/androidServerSheet.dart';
import 'package:kumaanime/ui/android/pages/info/androidSourceSheet.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/ui/pages/info.dart';

class AndroidInfoPage extends StatefulWidget {
  const AndroidInfoPage({super.key, this.targetEpisode});

  final int? targetEpisode;

  @override
  State<AndroidInfoPage> createState() => _AndroidInfoPageState();
}

class _AndroidInfoPageState extends State<AndroidInfoPage> {
  bool _about = false;
  bool _jumpedToTarget = false;

  void _maybeJumpToTargetEpisode(InfoProvider provider) {
    final target = widget.targetEpisode;
    if (_jumpedToTarget || target == null || target < 1) return;
    if (provider.foundName == null) return;
    final index = target - 1;
    if (index >= provider.epLinks.length) return;
    _jumpedToTarget = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openServer(context, provider, index, download: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final provider = context.watch<InfoProvider>();
    _maybeJumpToTargetEpisode(provider);

    if (provider.infoLoadError) {
      return Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: AndroidStateView(
            kind: AndroidStateKind.error,
            body: loc.imError,
            actionLabel: loc.imGoBack,
            onAction: () async {
              if (Navigator.of(context).canPop()) Navigator.of(context).pop();
            },
          ),
        ),
      );
    }

    if (!provider.dataLoaded) {
      return Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(backgroundColor: palette.background, foregroundColor: palette.text),
        body: const SafeArea(child: InfoPageMobileSkeleton()),
      );
    }

    final data = provider.data;
    final title = pickTitle(data.title);
    void saveBanner() => _bannerSheet(context, data, loc);
    return Scaffold(
      backgroundColor: palette.background,
      body: DetailView(
        title: title,
        onSaveBanner: saveBanner,
        hero: DetailHero(
          title: title,
          subtitle: data.title['native'],
          poster: data.cover,
          banner: data.banner,
          rating: data.rating?.toStringAsFixed(1),
          onLongPress: saveBanner,
          metadata: [
            data.type,
            if (data.status != null) _pretty(data.status!),
            if (data.duration.isNotEmpty && data.duration != '0') loc.imDurationMinutes(data.duration),
            if (data.episodes != null) loc.isecEpisodesCount('${data.episodes}'),
          ],
          actions: _actions(context, provider, data, loc),
        ),
        slivers: [
          if (data.genres.isNotEmpty) SliverToBoxAdapter(child: _genres(data)),
          if (data.synopsis?.trim().isNotEmpty ?? false)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: DetailSynopsis(text: data.synopsis!, title: loc.imSynopsis),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: FluentSegmented<bool>(
                margin: EdgeInsets.zero,
                values: const [false, true],
                selected: _about,
                labelOf: (about) => about ? loc.adAboutTab : loc.adEpisodesTab,
                onChanged: (value) => setState(() => _about = value),
              ),
            ),
          ),
          if (_about) ...[
            SliverToBoxAdapter(child: AppEntrance(index: 0, child: _infoTable(data, loc))),
            if (data.tags?.isNotEmpty ?? false) SliverToBoxAdapter(child: _tags(data, loc)),
            if (data.characters.isNotEmpty) SliverToBoxAdapter(child: _characters(data, loc)),
            if (data.related.isNotEmpty) SliverToBoxAdapter(child: _related(context, data, loc)),
          ] else
            ..._episodesTab(context, provider, loc),
          if (data.recommended.isNotEmpty) SliverToBoxAdapter(child: _recommended(data, loc)),
        ],
      ),
    );
  }

  Widget _genres(DatabaseInfo data) {
    final height = (MediaQuery.textScalerOf(context).scale(13) * 1.3 + 16).clamp(48.0, double.infinity);
    return SizedBox(
      height: height,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        scrollDirection: Axis.horizontal,
        itemCount: data.genres.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final genre = data.genres[index].toString();
          return FluentChip(
            label: genre,
            onTap: () => AndroidRoutes.push(context, AndroidGenreListPage(genre: genre)),
          );
        },
      ),
    );
  }

  Widget _actions(BuildContext context, InfoProvider provider,
      DatabaseInfo data, AppLocalizations loc) {
    final watched = provider.watched;
    final noEps = provider.foundName == null || provider.epLinks.isEmpty;
    final targetIndex = provider.nextEpisode;
    final label = provider.epSearcherror
        ? loc.adManualSearch
        : watched == 0 || noEps ? loc.imWatchNow : loc.adContinueEpisode(targetIndex + 1);

    return Row(children: [
      Expanded(
        child: AppButton.primary(
          label: label,
          icon: provider.epSearcherror ? AppIcons.search01 : AppIcons.play,
          loading: noEps && !provider.epSearcherror,
          expand: true,
          onPressed: provider.epSearcherror
              ? () => AndroidSourceSheet.show(context, provider)
              : noEps ? null : () => _openServer(context, provider, targetIndex, download: false),
        ),
      ),
      if (provider.loggedIn) ...[
        const SizedBox(width: AppSpacing.sm),
        AppIconButton(
          icon: InfoProvider.getTrackerIcon(provider.mediaListStatus),
          tooltip: loc.imStatus,
          size: 48,
          tonal: true,
          onPressed: () => AndroidListStatusSheet.show(context, provider),
        ),
      ],
      if (provider.started) ...[
        const SizedBox(width: AppSpacing.sm),
        AppIconButton(
          icon: AppIcons.delete02,
          tooltip: loc.adRemoveTitle,
          size: 48,
          tonal: true,
          onPressed: () => _removeFromList(context, provider, data, loc),
        ),
      ],
    ]);
  }

  Future<void> _removeFromList(BuildContext context, InfoProvider provider,
      DatabaseInfo data, AppLocalizations loc) async {
    final ok = await AppDialog.confirm(
      context,
      title: loc.adRemoveTitle,
      body: pickTitle(data.title),
      confirmLabel: loc.imYes,
      danger: true,
    );
    if (!ok) return;
    await provider.removeHistory();
  }

  Future<void> _openServer(BuildContext context, InfoProvider provider,
      int index, {required bool download}) async {
    await AndroidServerSheet.show(
      context,
      provider: provider,
      episodeIndex: index,
      download: download,
    );
  }

  List<Widget> _episodesTab(BuildContext context, InfoProvider provider, AppLocalizations loc) {
    final matched = provider.foundName != null;
    final status = matched ? loc.adMatched : provider.epSearcherror ? loc.adNotMatched : loc.sbSearching;
    final total = provider.epLinks.length;
    final pages = provider.visibleEpList;
    return [
      SliverToBoxAdapter(
        child: AppEntrance(
          index: 0,
          child: AppSurface(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            border: false,
            shadowLevel: 1,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FluentTile(
                icon: AppIcons.serverStack01,
                title: '${loc.adSource} · ${provider.selectedSource.name}',
                description: matched ? '$status · ${provider.foundName}' : status,
                trailing: AppIcon(AppIcons.arrowDown01, color: AppTokens.textSub, size: AppIconSize.md),
                onTap: () => AndroidSourceSheet.show(context, provider),
              ),
              if (matched && total > 0) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final dub in const [false, true])
                        FluentChip(
                          label: dub ? loc.imDub : loc.imSub,
                          selected: provider.preferDubs == dub,
                          onTap: () => provider.preferDubs = dub,
                        ),
                      Text(loc.homeEpisodeOf(provider.watched, total), style: AppTypography.caption),
                    ],
                  ),
                ),
                FluentProgressBar(value: (provider.watched / total).clamp(0.0, 1.0)),
              ],
            ]),
          ),
        ),
      ),
      if (matched && pages.length > 1)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (var i = 0; i < pages.length; i++)
                  FluentChip(
                    label: '${pages[i].first['realIndex'] + 1}–${pages[i].last['realIndex'] + 1}',
                    selected: provider.currentPageIndex == i,
                    onTap: () => provider.currentPageIndex = i,
                  ),
              ],
            ),
          ),
        ),
      _episodeList(context, provider, loc),
    ];
  }

  Widget _episodeList(BuildContext context, InfoProvider provider, AppLocalizations loc) {
    if (provider.epSearcherror) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AndroidStateView(
            kind: AndroidStateKind.noEpisodes,
            compact: true,
            actionLabel: loc.adManualSearch,
            onAction: () async => AndroidSourceSheet.show(context, provider),
          ),
        ),
      );
    }

    if (provider.foundName == null) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: 16),
          child: EpisodeChipsSkeleton(),
        ),
      );
    }

    final pages = provider.visibleEpList;
    if (pages.isEmpty || provider.currentPageIndex < 0 || provider.currentPageIndex >= pages.length ||
        pages[provider.currentPageIndex].isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(loc.wsNoEpisodesFound, style: context.appColors.typography.bodySub),
        ),
      );
    }

    final page = pages[provider.currentPageIndex];
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      sliver: SliverList.separated(
        key: ValueKey((provider.currentPageIndex, provider.selectedSource.identifier)),
        itemCount: page.length,
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, i) {
          final entry = page[i];
          final tile = _episodeTile(context, provider, loc,
              entry['realIndex'] as int, entry['epLink'] as EpisodeDetails);
          return i < 4 ? AppEntrance(index: i, child: tile) : tile;
        },
      ),
    );
  }

  Widget _episodeTile(BuildContext context, InfoProvider provider,
      AppLocalizations loc, int realIndex, EpisodeDetails ep) {
        final palette = context.appColors;
    final number = realIndex + 1;
    final watched = provider.watched;
    final isWatched = number <= watched;
    final isLast = number == watched;
    final progress = provider.episodeFraction(number);
    final thumbnail = ep.thumbnail?.trim() ?? '';
    final details = [
      if (isLast) loc.adLastWatched else if (isWatched) loc.langWatched,
      if (ep.isFiller == true) loc.adFiller,
      if (ep.hasDub == true) loc.imDub,
    ];
    final title = ep.episodeTitle?.trim() ?? '';
    final compact = MediaQuery.sizeOf(context).width < 360 || MediaQuery.textScalerOf(context).scale(15) > 20;
    final thumbWidth = thumbnail.isEmpty ? 44.0 : compact ? 60.0 : 88.0;
    return AppAnimatedCard(
      onTap: () => _openServer(context, provider, realIndex, download: false),
      padding: const EdgeInsets.all(AppSpacing.sm),
      selected: isLast,
      border: isLast,
      child: Row(children: [
        SizedBox(
          width: thumbWidth,
          height: compact ? 48 : 56,
          child: Stack(fit: StackFit.expand, children: [
            if (thumbnail.isNotEmpty) ...[
              FluentPoster(url: thumbnail, width: thumbWidth, radius: AppRadius.sm),
              Center(child: CircleAvatar(radius: 15, backgroundColor: palette.scrim,
                  child: const AppIcon(AppIcons.play, color: AppTokens.overlayIcon, size: AppIconSize.sm))),
            ] else
              Center(child: AppIcon(isWatched ? AppIcons.checkmarkCircle02 : AppIcons.playCircle,
                  color: isWatched ? palette.success : palette.text, size: AppIconSize.lg)),
            if (progress > 0)
              Align(alignment: Alignment.bottomCenter,
                  child: FluentProgressBar(value: progress)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title.isEmpty ? loc.tcEpisodeNumber(number) : '$number. $title',
              style: palette.typography.bodyStrong, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(details.join('  ·  '), style: palette.typography.caption),
          ],
        ])),
        AppIconButton(
          icon: AppIcons.download01,
          tooltip: '${loc.adDownloadEpisode} · ${loc.tcEpisodeNumber(number)}',
          size: 48,
          iconSize: AppIconSize.md,
          onPressed: () => _openServer(context, provider, realIndex, download: true),
        ),
      ]),
    );
  }

  Widget _infoTable(DatabaseInfo data, AppLocalizations loc) {
    final studios = data.studios.whereType<String>().where((s) => s.isNotEmpty);
    final rows = <(String, String)>[
      if (data.type.isNotEmpty) (loc.imType, _pretty(data.type)),
      if (data.status?.isNotEmpty == true) (loc.imStatus, _pretty(data.status!)),
      if (data.rating != null) (loc.imRating, '${data.rating!.toStringAsFixed(1)}/10'),
      if (data.episodes != null) (loc.imEpisodes, '${data.episodes}'),
      if (data.duration.isNotEmpty && data.duration != '0')
        (loc.imDuration, loc.imDurationMinutes(data.duration)),
      if ((data.aired['start'] ?? '').isNotEmpty) (loc.imStartDate, data.aired['start']!),
      if (studios.isNotEmpty) (loc.imStudios, studios.join(', ')),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return AppSurface(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(AppSpacing.lg),
      border: false,
      shadowLevel: 1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(loc.adInfoTable, style: AppTypography.subtitle)),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(builder: (context, box) {
          final columns = (box.maxWidth / MediaQuery.textScalerOf(context).scale(132)).floor().clamp(1, 4);
          final width = (box.maxWidth - (columns - 1) * AppSpacing.md) / columns;
          return Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            children: [
              for (final (name, value) in rows)
                SizedBox(width: width, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: AppTypography.caption),
                  Text(value, style: AppTypography.bodyStrong),
                ])),
            ],
          );
        }),
      ]),
    );
  }

  Widget _tags(DatabaseInfo data, AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(loc.imTags, style: AppTypography.subtitle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: data.tags!
                .map((t) => FluentChip(
                      label: t,
                      selected: false,
                      onTap: () => AndroidRoutes.push(
                          context, AndroidGenreListPage(genre: t, isTag: true)),
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _characters(DatabaseInfo data, AppLocalizations loc) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
          child: Text(loc.imCharacters, style: AppTypography.subtitle),
        ),
        AndroidHorizontalList(
          height: 165 + posterCaptionHeight(context),
          itemCount: data.characters.length,
          itemBuilder: (context, i) {
            final c = data.characters[i];
            return AndroidCharacterCard(
              name: (c['name'] ?? '').toString(),
              role: (c['role'] ?? '').toString(),
              image: (c['image'] ?? '').toString(),
            );
          },
        ),
      ],
    );
  }

  Widget _related(
      BuildContext context, DatabaseInfo data, AppLocalizations loc) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
          child: Text(loc.imRelated, style: context.appColors.typography.subtitle),
        ),
        AndroidHorizontalList(
          height: 165 + posterCaptionHeight(context),
          itemCount: data.related.length,
          itemBuilder: (context, i) {
            final item = data.related[i];
            final isAnime = item.type.toLowerCase() == 'anime';
            return AndroidCharacterCard(
              name: pickTitle(item.title),
              role: item.relationType ?? _pretty(item.type),
              image: item.cover,
              onTap: () {
                if (isAnime) {
                  AndroidRoutes.push(context, Info(id: item.id));
                } else {
                  AppNotification.warning(loc.imMangaNotSupported);
                }
              },
            );
          },
        ),
      ],
    );
  }

  Widget _recommended(DatabaseInfo data, AppLocalizations loc) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
          child: Text(loc.imRecommended, style: AppTypography.subtitle),
        ),
        AndroidHorizontalList(
          height: 177 * androidCardScale + posterCaptionHeight(context, metadata: false),
          itemCount: data.recommended.length,
          itemBuilder: (context, i) {
            final item = data.recommended[i];
            return AndroidPosterCard(
              id: item.id,
              title: pickTitle(item.title),
              cover: item.cover,
              rating: item.rating,
              isAnime: item.type.toLowerCase() == 'anime',
            );
          },
        ),
      ],
    );
  }

  void _bannerSheet(
      BuildContext context, DatabaseInfo data, AppLocalizations loc) {
    final img = (data.banner?.isNotEmpty ?? false) ? data.banner! : data.cover;
    final title = pickTitle(data.title);
    AppBottomSheet.show<void>(
      context,
      title: loc.imBannerTitle(title),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetOption(
            icon: AppIcons.download01,
            label: loc.imSave,
            selected: false,
            onTap: () async {
              Navigator.pop(context);
              try {
                await DownloadManager()
                    .addDownloadTask(img, '${title}_Banner');
                AppNotification.success(loc.imBannerSaved);
              } catch (_) {
                AppNotification.error(loc.imBannerSaveError);
              }
            },
          ),
        ],
      ),
    );
  }

  String _pretty(String value) {
    final cleaned = value.replaceAll('_', ' ').trim();
    if (cleaned.isEmpty) return cleaned;
    return cleaned[0].toUpperCase() + cleaned.substring(1).toLowerCase();
  }
}

