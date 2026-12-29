import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/data/subIndoWatched.dart';
import 'package:kumaanime/ui/models/providers/subIndoDetails.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/languageDetail.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/appWrapper.dart';
import 'package:kumaanime/ui/models/widgets/backButton.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/ui/pages/watch.dart';

class SubIndoDetailPage extends StatefulWidget {
  final String animeId;
  final AnimeLangSource source;

  const SubIndoDetailPage({super.key, required this.animeId, required this.source});

  @override
  State<SubIndoDetailPage> createState() => _SubIndoDetailPageState();
}

class _SubIndoDetailPageState extends State<SubIndoDetailPage> {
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

  void _openEpisodeDialog(SubIndoAnimeDetail detail) {
    showDialog(
      context: context,
      builder: (_) => _FluentEpisodeDialog(
        detail: detail,
        animeId: widget.animeId,
        source: _details.source,
        watched: _details.watched,
        lastWatched: _details.lastWatched,
        onRefreshWatched: _details.reloadWatched,
      ),
    );
  }

  void _playEpisodeAuto(SubIndoAnimeDetail detail, int episodeIndex) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FluentStreamLoadingDialog(
        detail: detail,
        animeId: widget.animeId,
        episodeIndex: episodeIndex,
        source: _details.source,
        onWatched: _details.reloadWatched,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      body: ListenableBuilder(
        listenable: _details,
        builder: (context, _) => switch (_details.detail) {
          null when _details.loading => Center(child: AppLoading(color: palette.accent, size: 40)),
          null => _errorBody(loc),
          SubIndoAnimeDetail anime => _fluentContent(loc, anime),
        },
      ),
    );
  }

  Widget _errorBody(AppLocalizations loc) {
    return SafeArea(
      child: Stack(
        children: [
          const Positioned(top: 16, left: 16, child: KumaBackButton()),
          Center(
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: AppTokens.layer,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline_rounded, size: 48, color: AppTokens.accent),
                  const SizedBox(height: 16),
                  Text(
                    loc.subIndoLoadError,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTokens.textSub, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: _details.load,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTokens.accent,
                      foregroundColor: AppTokens.onAccent,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(loc.retry),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fluentContent(AppLocalizations loc, SubIndoAnimeDetail detail) {
    final synopsis = _details.synopsis;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    void play(int index) => _playEpisodeAuto(detail, index);
    void episodes() => _openEpisodeDialog(detail);
    return DetailView(
      title: detail.title,
      hero: LanguageHero(
        detail: detail,
        banner: _details.enriched?.banner,
        watchLabel: loc.subIndoWatchNow,
        lastWatched: _details.lastWatched,
        onPlay: play,
        onEpisodes: episodes,
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (detail.genres.isNotEmpty) ...[
                  Text(detail.genres.map((g) => g.title).join('  ·  '), style: AppTypography.bodySub),
                  const SizedBox(height: 16),
                ],
                LanguageEpisodes(
                  detail: detail,
                  watched: _details.watched,
                  lastWatched: _details.lastWatched,
                  onPlay: play,
                  onEpisodes: episodes,
                ),
                if (synopsis.trim().isNotEmpty) ...[
                  const SizedBox(height: 24),
                  DetailSynopsis(text: synopsis, title: loc.subIndoSynopsis),
                ],
                ..._charactersFluentSection(loc),
                ..._recommendedFluentSection(loc),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _charactersFluentSection(AppLocalizations loc) {
    final chars = _details.enriched?.characters ?? const [];
    if (chars.isEmpty) return [];
    return [
      const SizedBox(height: 20),
      _fluentSectionCard(
        title: loc.subIndoCharacters,
        child: SizedBox(
          height: 200,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: chars.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) => _characterCard(chars[index]),
          ),
        ),
      ),
    ];
  }

  Widget _characterCard(Map<String, dynamic> character) {
    final name = (character['name'] ?? '').toString();
    final role = (character['role'] ?? '').toString();
    final image = (character['image'] ?? '').toString();
    return SizedBox(
      width: 110,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CachedNetworkImage(
              imageUrl: image,
              height: 140,
              width: 110,
              fit: BoxFit.cover,
              placeholder: (_, __) => Container(height: 140, width: 110, color: AppTokens.layer),
              errorWidget: (_, __, ___) => Container(
                height: 140,
                width: 110,
                color: AppTokens.layer,
                child: Icon(Icons.person_rounded, color: AppTokens.textSub),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppTokens.text, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          if (role.isNotEmpty)
            Text(
              role,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppTokens.textSub, fontSize: 11),
            ),
        ],
      ),
    );
  }

  List<Widget> _recommendedFluentSection(AppLocalizations loc) {
    final recs = _details.enriched?.recommended ?? const [];
    if (recs.isEmpty) return [];
    return [
      const SizedBox(height: 20),
      _fluentSectionCard(
        title: loc.subIndoRecommended,
        child: SizedBox(
          height: 250,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: recs.length,
            itemBuilder: (context, index) {
              final r = recs[index];
              return Cards.animeCard(
                r.id,
                r.title['english'] ?? r.title['romaji'] ?? '',
                r.cover,
                isMobile: true,
                rating: r.rating,
              );
            },
          ),
        ),
      ),
    ];
  }

  Widget _fluentSectionCard({required String title, required Widget child}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: AppTypography.subtitle),
      const SizedBox(height: 12),
      child,
    ]);
  }
}

class _FluentEpisodeDialog extends StatefulWidget {
  final SubIndoAnimeDetail detail;
  final String animeId;
  final AnimeLangSource source;
  final Set<int> watched;
  final int? lastWatched;
  final VoidCallback onRefreshWatched;

  const _FluentEpisodeDialog({
    required this.detail,
    required this.animeId,
    required this.source,
    required this.watched,
    required this.lastWatched,
    required this.onRefreshWatched,
  });

  @override
  State<_FluentEpisodeDialog> createState() => _FluentEpisodeDialogState();
}

class _FluentEpisodeDialogState extends State<_FluentEpisodeDialog> {
  late Set<int> _localWatched = Set.from(widget.watched);
  late int? _localLastWatched = widget.lastWatched;

  String get _watchKey => "${widget.source.watchedNamespace}:${widget.animeId}";

  void _playEpisodeAuto(int episodeIndex) {
    Navigator.pop(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FluentStreamLoadingDialog(
        detail: widget.detail,
        animeId: widget.animeId,
        episodeIndex: episodeIndex,
        source: widget.source,
        onWatched: widget.onRefreshWatched,
      ),
    );
  }

  Future<void> _markAll() async {
    final epNumbers = widget.detail.episodeList.map((e) => e.episodeNumber).toList();
    await SubIndoWatched.markAll(_watchKey, epNumbers);
    if (!mounted) return;
    setState(() {
      _localWatched.addAll(epNumbers);
    });
    widget.onRefreshWatched();
  }

  Future<void> _reset() async {
    final loc = AppLocalizations.of(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTokens.sheet,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(loc.resetProgressConfirm, style: TextStyle(color: AppTokens.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(loc.sidNo)),
          TextButton(
            onPressed: () async {
              await SubIndoWatched.reset(_watchKey);
              if (!mounted) return;
              setState(() {
                _localWatched.clear();
                _localLastWatched = null;
              });
              widget.onRefreshWatched();
              if (mounted) Navigator.pop(context);
            },
            style: TextButton.styleFrom(foregroundColor: AppTokens.accent),
            child: Text(loc.resetProgress),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final detail = widget.detail;
    final watchedCount = _localWatched.length;
    final totalCount = detail.episodeList.length;

    return Dialog(
      backgroundColor: palette.sheet,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 560,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: palette.sheet,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Fluent Dialog Header
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: CachedNetworkImage(
                    imageUrl: detail.poster,
                    width: 36,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.subIndoSelectEpisode,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.textSub, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: loc.markAllWatched,
                  onPressed: _markAll,
                  icon: Icon(Icons.done_all_rounded, color: palette.textSub, size: 20),
                ),
                IconButton(
                  tooltip: loc.resetProgress,
                  onPressed: _reset,
                  icon: Icon(Icons.restart_alt_rounded, color: palette.textSub, size: 20),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: Icon(Icons.close_rounded, color: palette.textSub, size: 22),
                ),
              ],
            ),
            Divider(height: 24, color: palette.stroke),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: totalCount,
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: MediaQuery.textScalerOf(context).scale(48) + 48,
                  mainAxisExtent: MediaQuery.textScalerOf(context).scale(20) + 32,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemBuilder: (context, index) {
                  final number = detail.episodeList[index].episodeNumber;
                  return EpisodeButton(
                    number: number,
                    watched: _localWatched.contains(number),
                    selected: _localLastWatched == number,
                    onPressed: () => _playEpisodeAuto(index),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            Wrap(spacing: 16, runSpacing: 4, children: [
              Text(loc.homeEpisodeOf(watchedCount, totalCount), style: palette.typography.caption),
              if (_localLastWatched != null)
                Text('${loc.adLastWatched}: $_localLastWatched', style: palette.typography.caption),
            ]),
          ],
        ),
      ),
    );
  }
}

class _FluentStreamLoadingDialog extends StatefulWidget {
  final SubIndoAnimeDetail detail;
  final String animeId;
  final int episodeIndex;
  final AnimeLangSource source;
  final VoidCallback onWatched;

  const _FluentStreamLoadingDialog({
    required this.detail,
    required this.animeId,
    required this.episodeIndex,
    required this.source,
    required this.onWatched,
  });

  @override
  State<_FluentStreamLoadingDialog> createState() => _FluentStreamLoadingDialogState();
}

class _FluentStreamLoadingDialogState extends State<_FluentStreamLoadingDialog> {
  bool _cancelled = false;
  bool _launched = false;

  @override
  void initState() {
    super.initState();
    _startAutoStream();
  }

  Future<void> _startAutoStream() async {
    final ep = widget.detail.episodeList[widget.episodeIndex];
    List<VideoStream> fetchedStreams = [];

    final seenUrls = <String>{};
    try {
      await widget.source.getStreams(ep.episodeLink, (list, finished) {
        if (!mounted || _cancelled || _launched) return;
        for (final s in list) {
          if (seenUrls.add(s.url)) fetchedStreams.add(s);
        }
        if (finished && fetchedStreams.isNotEmpty) {
          _launched = true;
          _launchPlayer(List.of(fetchedStreams));
        }
      }).timeout(const Duration(seconds: 35));

      if (!_cancelled && !_launched && mounted) {
        if (fetchedStreams.isNotEmpty) {
          _launched = true;
          _launchPlayer(List.of(fetchedStreams));
        } else {
          final message = AppLocalizations.of(context).langNoStream;
          Navigator.pop(context);
          AppNotification.warning(message);
        }
      }
    } catch (_) {
      if (!_cancelled && !_launched && mounted) {
        if (fetchedStreams.isNotEmpty) {
          _launched = true;
          _launchPlayer(List.of(fetchedStreams));
        } else {
          final message = AppLocalizations.of(context).langStreamFailed;
          Navigator.pop(context);
          AppNotification.error(message);
        }
      }
    }
  }

  void _launchPlayer(List<VideoStream> streams) {
    if (_cancelled || !mounted) return;

    final controller = Platform.isAndroid ? BetterPlayerWrapper() : FvpWrapper();
    final navigatorState = Platform.isWindows ? AppWrapper.navKey.currentState : Navigator.of(context);
    final detail = widget.detail;

    final onWatched = widget.onWatched;

    Navigator.pop(context, true);

    navigatorState?.push(
      MaterialPageRoute(
        builder: (context) => MultiProvider(
          providers: [
            ChangeNotifierProvider(
              create: (context) => PlayerDataProvider(
                initialStreams: streams,
                initialStream: streams[0],
                epLinks: detail.episodeList,
                showTitle: detail.title,
                coverImageUrl: detail.poster,
                showId: 0,
                contentId:
                    '${widget.source.watchedNamespace}:${widget.animeId}',
                totalEpisodes: int.tryParse(detail.episodes ?? '') ?? detail.episodeList.length,
                rating: double.tryParse(detail.score ?? ''),
                selectedSource: widget.source.playerSourceId,
                startIndex: widget.episodeIndex,
                altDatabases: const [],
                lastWatchDuration: null,
                contentKind: detail.isMovie ? ContentKind.movie : ContentKind.anime,
              ),
            ),
            ChangeNotifierProvider(
              create: (context) => PlayerProvider(controller, false),
            ),
          ],
          child: Watch(controller: controller),
        ),
      ),
    ).then((_) => onWatched());
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final epNum = widget.detail.episodeList[widget.episodeIndex].episodeNumber;

    return Dialog(
      backgroundColor: palette.sheet,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 380,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: palette.sheet,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Menyiapkan Video",
              style: TextStyle(
                color: palette.text,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.detail.isMovie && widget.detail.episodeList.length == 1
                  ? widget.detail.title
                  : "${widget.detail.title} - Eps $epNum",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textSub, fontSize: 13),
            ),
            const SizedBox(height: 24),
            AppLoading(color: palette.accent, size: 42),
            const SizedBox(height: 20),
            Text(
              "Memilih server terbaik secara otomatis...\nMohon tunggu sebentar.",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSub.withValues(alpha: 0.8),
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: () {
                _cancelled = true;
                Navigator.pop(context);
              },
              child: Text(
                "Batal",
                style: TextStyle(color: palette.textSub, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
