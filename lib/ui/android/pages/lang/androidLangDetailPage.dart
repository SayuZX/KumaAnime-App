import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/data/subIndoWatched.dart';
import 'package:kumaanime/ui/models/providers/subIndoDetails.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/languageDetail.dart';

class AndroidLangDetailPage extends StatefulWidget {
  final String animeId;
  final AnimeLangSource source;

  const AndroidLangDetailPage(
      {super.key, required this.animeId, required this.source});

  @override
  State<AndroidLangDetailPage> createState() => _AndroidLangDetailPageState();
}

class _AndroidLangDetailPageState extends State<AndroidLangDetailPage> {
  late final _details = SubIndoDetails(widget.source, widget.animeId);

  @override
  void initState() {
    super.initState();
    _details.load();
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _openEpisodeSheet(SubIndoAnimeDetail detail) async {
    final loc = AppLocalizations.of(context);
    await AppBottomSheet.show<void>(
      context,
      title: loc.langEpisodes,
      titleTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            icon: AppIcons.checkmarkCircle02,
            tooltip: loc.langMarkAll,
            size: 48,
            iconSize: AppIconSize.md,
            onPressed: () {
              Navigator.pop(context);
              _markAll();
            },
          ),
          AppIconButton(
            icon: AppIcons.refresh,
            tooltip: loc.langReset,
            size: 48,
            iconSize: AppIconSize.md,
            onPressed: () {
              Navigator.pop(context);
              _resetProgress();
            },
          ),
        ],
      ),
      scrollable: false,
      child: GridView.builder(
        shrinkWrap: true,
        itemCount: detail.episodeList.length,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: MediaQuery.textScalerOf(context).scale(48) + 48,
          mainAxisExtent: MediaQuery.textScalerOf(context).scale(20) + 32,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemBuilder: (context, i) {
          final number = detail.episodeList[i].episodeNumber;
          return EpisodeButton(
            number: number,
            watched: _details.watched.contains(number),
            selected: _details.lastWatched == number,
            onPressed: () {
              Navigator.pop(context);
              _playEpisode(detail, i);
            },
          );
        },
      ),
    );
  }

  Future<void> _playEpisode(SubIndoAnimeDetail detail, int index) async {
    final loc = AppLocalizations.of(context);
    final ep = detail.episodeList[index];
    final result = await AppBottomSheet.show<_StreamResult>(
      context,
      title: loc.langLoadingStream,
      isDismissible: false,
      scrollable: false,
      child: _StreamLoadingBody(source: _details.source, episodeId: ep.episodeLink),
    );
    if (!mounted || result == null) return;
    if (result.streams.isEmpty) {
      if (result.error) {
        AppNotification.error(loc.langStreamFailed);
      } else {
        AppNotification.warning(loc.langNoStream);
      }
      return;
    }
    await AndroidRoutes.openWatch(
      context,
      streams: result.streams,
      initialStream: result.streams.first,
      epLinks: detail.episodeList,
      showTitle: detail.title,
      coverImageUrl: detail.poster,
      showId: 0,
      contentId: _details.watchKey,
      totalEpisodes: int.tryParse(detail.episodes ?? '') ?? detail.episodeList.length,
      rating: double.tryParse(detail.score ?? ''),
      selectedSource: _details.source.playerSourceId,
      startIndex: index,
      altDatabases: const [],
      lastWatchDuration: null,
      contentKind: detail.isMovie ? ContentKind.movie : ContentKind.anime,
    );
    _details.reloadWatched();
  }

  Future<void> _markAll() async {
    final detail = _details.detail;
    if (detail == null) return;
    final numbers = detail.episodeList.map((e) => e.episodeNumber).toList();
    await SubIndoWatched.markAll(_details.watchKey, numbers);
    _details.reloadWatched();
  }

  Future<void> _resetProgress() async {
    final loc = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      title: loc.langReset,
      body: loc.resetProgressConfirm,
      confirmLabel: loc.langReset,
      danger: true,
    );
    if (!ok) return;
    await SubIndoWatched.reset(_details.watchKey);
    _details.reloadWatched();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _details,
      builder: (context, _) {
        final detail = _details.detail;
        return Scaffold(
          backgroundColor: palette.background,
          appBar: detail == null
              ? AppBar(backgroundColor: palette.background, foregroundColor: palette.text)
              : null,
          body: switch (detail) {
            null when _details.loading => const SafeArea(child: InfoPageMobileSkeleton()),
            null => SafeArea(
              child: AndroidStateView.error(
                onAction: _details.load,
                body: loc.subIndoLoadError,
              ),
            ),
            SubIndoAnimeDetail anime => _content(loc, anime),
          },
        );
      },
    );
  }

  Widget _content(AppLocalizations loc, SubIndoAnimeDetail detail) {
    final synopsis = _details.synopsis;
    final aired = detail.aired?.trim() ?? '';
    final studios = detail.studios?.trim() ?? '';
    void play(int index) => _playEpisode(detail, index);
    void episodes() => _openEpisodeSheet(detail);
    return DetailView(
      title: detail.title,
      hero: LanguageHero(
        detail: detail,
        banner: _details.enriched?.banner,
        watchLabel: loc.langWatchNow,
        lastWatched: _details.lastWatched,
        onPlay: play,
        onEpisodes: episodes,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (detail.genres.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(detail.genres.map((g) => g.title).join('  ·  '), style: AppTypography.bodySub),
                ),
              if (!detail.isMovie && detail.episodeList.isNotEmpty)
                AppEntrance(
                  index: 1,
                  child: AppSurface(
                    margin: const EdgeInsets.only(top: AppSpacing.md),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    border: false,
                    shadowLevel: 1,
                    child: LanguageEpisodes(
                      detail: detail,
                      watched: _details.watched,
                      lastWatched: _details.lastWatched,
                      onPlay: play,
                      onEpisodes: episodes,
                    ),
                  ),
                ),
              if (synopsis.trim().isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                DetailSynopsis(text: synopsis, title: loc.subIndoSynopsis),
              ],
              if (aired.isNotEmpty || studios.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: Wrap(
                    spacing: AppSpacing.xxl,
                    runSpacing: AppSpacing.md,
                    children: [
                      for (final (label, value) in [(loc.imStartDate, aired), (loc.imStudios, studios)])
                        if (value.isNotEmpty)
                          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(label, style: AppTypography.caption),
                            Text(value, style: AppTypography.bodyStrong),
                          ]),
                    ],
                  ),
                ),
            ]),
          ),
        ),
        SliverToBoxAdapter(child: _characters(loc)),
        SliverToBoxAdapter(child: _recommended(loc)),
      ],
    );
  }

  Widget _characters(AppLocalizations loc) {
    final chars = _details.enriched?.characters ?? const [];
    if (chars.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(loc.subIndoCharacters, style: AppTypography.subtitle),
          ),
          const SizedBox(height: 10),
          AndroidHorizontalList(
            height: 165 + posterCaptionHeight(context),
            itemCount: chars.length,
            itemBuilder: (context, i) {
              final c = chars[i];
              return AndroidCharacterCard(
                name: (c['name'] ?? '').toString(),
                role: (c['role'] ?? '').toString(),
                image: (c['image'] ?? '').toString(),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _recommended(AppLocalizations loc) {
    final recs = _details.enriched?.recommended ?? const [];
    if (recs.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(loc.subIndoRecommended, style: AppTypography.subtitle),
          ),
          const SizedBox(height: 10),
          AndroidHorizontalList(
            height: 177 * androidCardScale + posterCaptionHeight(context, metadata: false),
            itemCount: recs.length,
            itemBuilder: (context, i) {
              final r = recs[i];
              return AndroidPosterCard(
                id: r.id,
                title: pickTitle(r.title),
                cover: r.cover,
                rating: r.rating,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _StreamResult {
  final List<VideoStream> streams;
  final bool error;

  const _StreamResult(this.streams, {this.error = false});
}

class _StreamLoadingBody extends StatefulWidget {
  final AnimeLangSource source;
  final String episodeId;

  const _StreamLoadingBody({required this.source, required this.episodeId});

  @override
  State<_StreamLoadingBody> createState() => _StreamLoadingBodyState();
}

class _StreamLoadingBodyState extends State<_StreamLoadingBody> {
  bool _done = false;
  final List<VideoStream> _streams = [];

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final seen = <String>{};
    try {
      await widget.source.getStreams(widget.episodeId, (list, finished) {
        if (_done || !mounted) return;
        for (final s in list) {
          if (seen.add(s.url)) _streams.add(s);
        }
        if (finished && _streams.isNotEmpty) {
          _finish(_StreamResult(List.of(_streams)));
        }
      }).timeout(const Duration(seconds: 35));
      if (!_done && mounted) {
        _finish(_streams.isNotEmpty
            ? _StreamResult(List.of(_streams))
            : const _StreamResult([]));
      }
    } catch (_) {
      if (!_done && mounted) {
        _finish(_streams.isNotEmpty
            ? _StreamResult(List.of(_streams))
            : const _StreamResult([], error: true));
      }
    }
  }

  void _finish(_StreamResult result) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppLoading(size: 36, color: context.appColors.accent),
          const SizedBox(height: 24),
          AppButton.subtle(
            label: loc.langCancel,
            onPressed: () {
              _done = true;
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}
