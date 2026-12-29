import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/pencuriMovie.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/data/subIndoWatched.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmCard.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart' show streamQualityRank;
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';

class AndroidFilmDetailPage extends StatefulWidget {
  final String filmId;
  final String? fallbackTitle;
  final FilmSource? sourceHint;

  const AndroidFilmDetailPage({super.key, required this.filmId, this.fallbackTitle, this.sourceHint});

  @override
  State<AndroidFilmDetailPage> createState() => _AndroidFilmDetailPageState();
}

class _AndroidFilmDetailPageState extends State<AndroidFilmDetailPage> {
  final FilmRepository _repo = FilmRepository.instance;
  final Lk21Provider _lk21 = Lk21Provider();
  final PencuriMovieProvider _pencuri = PencuriMovieProvider();

  Lk21FilmDetail? _detail;
  bool _loading = true;
  bool _error = false;
  Object? _failure;

  String get _watchKey => 'lk21:${widget.filmId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
      _failure = null;
    });
    try {
      final detail = await _repo.detail(widget.filmId, sourceHint: widget.sourceHint);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _failure = error;
        _loading = false;
      });
    }
  }

  Future<void> _watch(Lk21FilmDetail detail, {int index = 0}) async {
    final loc = AppLocalizations.of(context);
    if (detail.episodeList.isEmpty) {
      AppNotification.warning(loc.filmNoStream);
      return;
    }
    final ep = detail.episodeList[index];

    final result = await AppBottomSheet.show<_FilmStreamResult>(
      context,
      title: loc.filmLoadingStream,
      isDismissible: false,
      scrollable: false,
      child: _FilmStreamLoadingBody(detail: detail, episodeId: ep.episodeLink, metadata: ep.metadata),
    );

    if (!mounted || result == null) return;

    if (result.streams.isEmpty) {
      final base = result.error ? loc.filmStreamFailed : loc.filmNoStream;
      final reason = result.reason?.trim();
      final notify =
          result.error ? AppNotification.error : AppNotification.warning;
      notify(reason == null || reason.isEmpty ? base : '$base\n$reason');
      return;
    }

    final toPlay = await AppBottomSheet.show<VideoStream>(
      context,
      title: loc.filmWatch,
      heightFactor: 0.78,
      child: _FilmServerSheetBody(streams: result.streams),
    );
    if (!mounted || toPlay == null) return;
    final source = FilmRepository.sourceOfDetail(detail);
    final playerSource = switch (source) {
      FilmSource.pencuri => _pencuri.playerSourceId,
      FilmSource.cyberfort => FilmRepository.instance.cyberfortProvider.playerSourceId,
      FilmSource.archive => FilmRepository.instance.archiveProvider.playerSourceId,
      FilmSource.lk21 => _lk21.playerSourceId,
    };
    await SubIndoWatched.mark(_watchKey, ep.episodeNumber);
    if (!mounted) return;
    await AndroidRoutes.openWatch(
      context,
      streams: result.streams,
      initialStream: toPlay,
      epLinks: detail.episodeList,
      contentId: detail.filmId,
      showTitle: detail.title,
      coverImageUrl: detail.poster,
      showId: 0,
      selectedSource: playerSource,
      startIndex: index,
      altDatabases: const [],
      lastWatchDuration: null,
      contentKind: ContentKind.movie,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: _loading || _error ? AppBar(backgroundColor: palette.background,
          foregroundColor: palette.text, title: Text(widget.fallbackTitle ?? '',
              style: palette.typography.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)) : null,
      body: _loading
          ? const _FilmDetailSkeleton()
          : (_error || _detail == null)
              ? SafeArea(
                  child: AndroidStateView.error(
                    onAction: _load,
                    body: FilmRepository.isSourceUnavailable(_failure)
                        ? loc.filmSourceUnavailable
                        : loc.filmLoadError,
                  ),
                )
              : _content(loc, _detail!),
    );
  }

  Widget _content(AppLocalizations loc, Lk21FilmDetail detail) {
    final rating = detail.ratingValue;
    final title = detail.title.isEmpty ? widget.fallbackTitle ?? '' : detail.title;
    final episodes = detail.episodeList;
    return DetailView(
      title: title,
      hero: DetailHero(
        title: title,
        poster: detail.poster,
        rating: rating != null && rating > 0 ? rating.toStringAsFixed(1) : null,
        metadata: [
          if ((detail.votes ?? 0) > 0) loc.filmVotes(detail.votes!),
          detail.year,
          detail.duration,
          detail.resolution ?? detail.quality,
          detail.country,
        ],
        actions: AppButton.primary(
          label: loc.filmWatch,
          icon: AppIcons.play,
          expand: true,
          onPressed: () => _watch(detail),
        ),
      ),
      slivers: [
        if (detail.genres.isNotEmpty) SliverToBoxAdapter(child: _genres(detail)),
        if (detail.synopsis.trim().isNotEmpty)
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: DetailSynopsis(text: detail.synopsis, title: loc.subIndoSynopsis),
          )),
        SliverToBoxAdapter(child: _credits(loc, detail)),
        if (episodes.length > 1) ...[
          SliverToBoxAdapter(child: FluentSectionHeader(
            title: loc.pcEpisodes, padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          )),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            sliver: SliverList.separated(
              itemCount: episodes.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, i) {
                final episode = episodes[i];
                final title = episode.episodeTitle?.trim() ?? '';
                final row = AppAnimatedCard(
                  onTap: () => _watch(detail, index: i),
                  border: false,
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(children: [
                    AppIcon(AppIcons.playCircle, size: AppIconSize.lg, color: AppTokens.text),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(loc.tcEpisodeNumber(episode.episodeNumber), style: AppTypography.bodyStrong),
                      if (title.isNotEmpty) Text(title, style: AppTypography.caption),
                    ])),
                  ]),
                );
                return i < 4 ? AppEntrance(index: i, child: row) : row;
              },
            ),
          ),
        ],
        if (detail.related.isNotEmpty) SliverToBoxAdapter(child: _related(loc, detail)),
      ],
    );
  }

  Widget _genres(Lk21FilmDetail detail) {
    final src = FilmRepository.sourceOfDetail(detail);
    final height = (MediaQuery.textScalerOf(context).scale(13) * 1.3 + 16).clamp(48.0, double.infinity);
    return SizedBox(
      height: height,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        scrollDirection: Axis.horizontal,
        itemCount: detail.genres.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final genre = detail.genres[index];
          return FluentChip(
            label: genre.title,
            onTap: () => AndroidRoutes.push(context, AndroidFilmPage(initialGenre: genre, initialSource: src)),
          );
        },
      ),
    );
  }

  Widget _credits(AppLocalizations loc, Lk21FilmDetail detail) {
    final director = detail.director?.trim() ?? '';
    final cast = detail.cast.where((e) => e.trim().isNotEmpty).join(', ');
    if (director.isEmpty && cast.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: AppSurface(
        padding: const EdgeInsets.all(AppSpacing.lg),
        border: false,
        shadowLevel: 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (director.isNotEmpty) _creditRow(AppIcons.videoReplay, loc.filmDirector, director),
            if (director.isNotEmpty && cast.isNotEmpty) const SizedBox(height: AppSpacing.md),
            if (cast.isNotEmpty) _creditRow(AppIcons.userMultiple, loc.filmCast, cast),
          ],
        ),
      ),
    );
  }

  Widget _creditRow(Object icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIcon(icon, size: AppIconSize.md, color: AppTokens.textSub),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTypography.caption),
              const SizedBox(height: AppSpacing.xs),
              Text(value, style: AppTypography.bodyStrong),
            ],
          ),
        ),
      ],
    );
  }

  Widget _related(AppLocalizations loc, Lk21FilmDetail detail) {
    final w = 118 * androidCardScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FluentSectionHeader(title: loc.filmRelated, padding: const EdgeInsets.fromLTRB(16, 24, 12, 10)),
        AndroidHorizontalList(
          height: w * 1.5 + posterCaptionHeight(context),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: detail.related.length,
          itemBuilder: (context, i) {
            final film = detail.related[i];
            return SizedBox(
              width: w,
              child: AndroidFilmCard(
                film: film,
                onTap: () => AndroidRoutes.push(
                  context,
                  AndroidFilmDetailPage(
                    filmId: film.filmId,
                    fallbackTitle: film.title,
                    sourceHint: FilmRepository.sourceOf(film),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _FilmDetailSkeleton extends StatelessWidget {
  const _FilmDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: const [
          ShimmerBox(height: 300, radius: 0),
          Padding(padding: EdgeInsets.fromLTRB(16, 18, 16, 0), child: ShimmerBox(height: 24, radius: 6, alpha: 0.4)),
          Padding(padding: EdgeInsets.fromLTRB(16, 12, 120, 0), child: ShimmerBox(height: 14, radius: 4, alpha: 0.3)),
          Padding(padding: EdgeInsets.fromLTRB(16, 18, 16, 0), child: ShimmerBox(height: 48, radius: 12, alpha: 0.35)),
          Padding(padding: EdgeInsets.fromLTRB(16, 22, 16, 0), child: ShimmerBox(height: 104, radius: 8, alpha: 0.25)),
        ],
      ),
    );
  }
}

class _FilmStreamResult {
  final List<VideoStream> streams;
  final bool error;
  final String? reason;
  const _FilmStreamResult(this.streams, {this.error = false, this.reason});
}

class _FilmStreamLoadingBody extends StatefulWidget {
  final Lk21FilmDetail detail;
  final String episodeId;
  final String? metadata;

  const _FilmStreamLoadingBody({required this.detail, required this.episodeId, this.metadata});

  @override
  State<_FilmStreamLoadingBody> createState() => _FilmStreamLoadingBodyState();
}

class _FilmStreamLoadingBodyState extends State<_FilmStreamLoadingBody> {
  bool _done = false;
  final List<VideoStream> _streams = [];

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await FilmRepository.instance.getStreamsForDetail(
        widget.detail,
        widget.episodeId,
        (list, finished) {
          if (_done || !mounted) return;
          final seen = _streams.map((e) => e.url).toSet();
          _streams.addAll(list.where((e) => seen.add(e.url)));
        },
        metadata: widget.metadata,
      );
      if (_done || !mounted) return;
      _finish(_streams.isEmpty ? const _FilmStreamResult([]) : _FilmStreamResult(List.of(_streams)));
    } catch (err) {
      if (_done || !mounted) return;
      if (_streams.isNotEmpty) {
        _finish(_FilmStreamResult(List.of(_streams)));
        return;
      }
      _finish(_FilmStreamResult(const [], error: true, reason: _reasonOf(err)));
    }
  }

  String? _reasonOf(Object err) {
    if (err is Lk21Exception) {
      final detail = err.message.trim();
      return detail.isEmpty ? err.kind.name : detail;
    }
    try {
      final d = (err as dynamic).message?.toString().trim();
      if (d != null && d.isNotEmpty) return d;
    } catch (_) {}
    return null;
  }

  void _finish(_FilmStreamResult result) {
    if (_done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppLoading(size: 36, color: palette.accent),
          const SizedBox(height: 14),
          Text(widget.detail.title, textAlign: TextAlign.center, style: palette.typography.bodySub),
          const SizedBox(height: 16),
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

class _FilmServerSheetBody extends StatefulWidget {
  const _FilmServerSheetBody({required this.streams});
  final List<VideoStream> streams;

  @override
  State<_FilmServerSheetBody> createState() => _FilmServerSheetBodyState();
}

class _FilmServerSheetBodyState extends State<_FilmServerSheetBody> {
  bool _byQuality = false;

  // Keep master URLs, headers and alternate audio renditions together. HLS
  // variants are selected by the player after it parses the chosen server.
  late final _sorted = [...widget.streams]
    ..sort((a, b) => streamQualityRank(b.quality).compareTo(streamQualityRank(a.quality)));
  late final _servers = _groupServers();

  Map<String, List<VideoStream>> _groupServers() {
    final servers = <String, List<VideoStream>>{};
    for (final stream in _sorted) {
      (servers[stream.server] ??= []).add(stream);
    }
    return servers;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FluentSegmented<bool>(
          values: const [false, true],
          selected: _byQuality,
          labelOf: (quality) => quality ? loc.pcQuality : '${loc.pcServers} (${_servers.length})',
          onChanged: (value) => setState(() => _byQuality = value),
          margin: EdgeInsets.zero,
        ),
        if (_byQuality) ...[
          const SizedBox(height: 12),
          for (final stream in _sorted)
            AppSheetOption(
              icon: AppIcons.play,
              label: stream.quality,
              description: stream.server,
              selected: false,
              trailing: stream.backup ? FluentPill(label: loc.ccBackup) : null,
              onTap: () => Navigator.pop(context, stream),
            ),
        ] else
          for (final group in _servers.entries) ...[
            const SizedBox(height: 16),
            Text(group.key, style: context.appColors.typography.bodyStrong),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final stream in group.value)
                  FluentChip(
                    icon: AppIcons.play,
                    label: stream.backup ? '${stream.quality} · ${loc.ccBackup}' : stream.quality,
                    onTap: () => Navigator.pop(context, stream),
                  ),
              ],
            ),
          ],
      ],
    );
  }
}
