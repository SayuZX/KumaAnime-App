import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart' show pickTitle;
import 'package:kumaanime/ui/android/logic/serverAggregator.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';

class AndroidServerSheet {
  static Future<bool?> show(
    BuildContext context, {
    required InfoProvider provider,
    required int episodeIndex,
    required bool download,
  }) {
    final loc = AppLocalizations.of(context);
    return AppBottomSheet.show<bool>(
      context,
      title: download ? loc.adDownloadEpisode : loc.sssSelectServer,
      heightFactor: 0.8,
      child: _AndroidServerSheetBody(
        pageContext: context,
        provider: provider,
        episodeIndex: episodeIndex,
        download: download,
      ),
    );
  }
}

class _AndroidServerSheetBody extends StatefulWidget {
  final BuildContext pageContext;
  final InfoProvider provider;
  final int episodeIndex;
  final bool download;

  const _AndroidServerSheetBody({
    required this.pageContext,
    required this.provider,
    required this.episodeIndex,
    required this.download,
  });

  @override
  State<_AndroidServerSheetBody> createState() =>
      _AndroidServerSheetBodyState();
}

class _AndroidServerSheetBodyState extends State<_AndroidServerSheetBody> {
  final List<VideoStream> _streams = [];
  final List<Map<String, String>> _qualities = [];
  int _primaryCount = 0;
  bool _primaryLoading = true;
  bool _aggregating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _mergeStreams(List<VideoStream> incoming) {
    final existing = _streams.map((e) => e.dedupKey).toSet();
    for (final stream in incoming) {
      if (stream.hasCompleteProvenance && existing.add(stream.dedupKey)) {
        _streams.add(stream);
      }
    }
  }

  Future<void> _load() async {
    final epLink = widget.provider.epLinks[widget.episodeIndex];
    if (widget.download) {
      try {
        await widget.provider.sourceManager.getDownloadSources(
          widget.provider.selectedSource.identifier,
          epLink.episodeLink,
          (list, finished) {
            if (!mounted) return;
            setState(() {
              for (final element in list) {
                if (element.hasCompleteProvenance) {
                  _qualities.add(_qualityFromStream(element));
                }
              }
              if (finished) _primaryLoading = false;
            });
          },
          dub: widget.provider.preferDubs,
          metadata: epLink.metadata,
          context: epLink.streamContext,
        );
      } catch (err) {
        if (err is UnimplementedError) {
          await _loadStreamsForDownload(epLink);
        }
      }
    } else {
      await widget.provider.sourceManager.getStreams(
        widget.provider.selectedSource.identifier,
        epLink.episodeLink,
        (list, finished) {
          if (!mounted) return;
          setState(() {
            _mergeStreams(list);
            if (finished) {
              _primaryCount = _streams.length;
              _primaryLoading = false;
              _startAggregation();
            }
          });
        },
        dub: widget.provider.preferDubs,
        metadata: epLink.metadata,
        context: epLink.streamContext,
      );
    }
  }

  Future<void> _loadStreamsForDownload(EpisodeDetails epLink) async {
    await widget.provider.sourceManager.getStreams(
      widget.provider.selectedSource.identifier,
      epLink.episodeLink,
      (list, finished) async {
        for (final element in list.where(
          (item) => item.hasCompleteProvenance,
        )) {
          if (element.quality == "multi-quality" || element.quality == "auto") {
            await _resolveMultiQuality(element);
          } else if (mounted) {
            setState(() => _qualities.add(_qualityFromStream(element)));
          }
        }
        if (finished && mounted) setState(() => _primaryLoading = false);
      },
      dub: widget.provider.preferDubs,
      metadata: epLink.metadata,
      context: epLink.streamContext,
    );
  }

  Map<String, String> _qualityFromStream(VideoStream element) {
    return {
      'url': element.url,
      'server':
          "${element.server} ${element.backup ? "- ${AppLocalizations.of(context).sssBackup}" : ""}",
      'quality': element.quality,
      'headers': jsonEncode(element.customHeaders ?? {}),
      'subtitle': element.subtitle ?? "",
    };
  }

  Future<void> _resolveMultiQuality(VideoStream source) async {
    final list =
        await parseMasterPlaylist(
          source.url,
          customHeader: source.customHeaders,
        ).catchError((e) {
          return ParsedHlsMaster(audioStreams: [], qualityStreams: []);
        });
    if (!mounted) return;
    final loc = AppLocalizations.of(context);
    setState(() {
      for (final q in list.qualityStreams) {
        _qualities.add({
          'url': q.url,
          'quality': q.quality,
          'server':
              "${source.server} ${source.backup ? "- ${loc.sssBackup}" : ""}",
          'headers': jsonEncode(source.customHeaders ?? {}),
          'subtitle': source.subtitle ?? "",
        });
      }
    });
  }

  void _startAggregation() {
    setState(() => _aggregating = true);
    aggregateServers(widget.provider, widget.episodeIndex).listen(
      (batch) {
        if (!mounted) return;
        setState(() => _mergeStreams(batch));
      },
      onDone: () {
        if (mounted) setState(() => _aggregating = false);
      },
      onError: (_) {
        if (mounted) setState(() => _aggregating = false);
      },
    );
  }

  Future<void> _onTapStream(VideoStream tapped) async {
    final provider = widget.provider;
    final title = pickTitle(provider.data.title);
    Navigator.of(context).pop(true);
    await AndroidRoutes.openWatch(
      widget.pageContext,
      streams: _streams,
      initialStream: tapped,
      epLinks: provider.epLinks,
      showTitle: title,
      coverImageUrl: provider.data.cover,
      showId: provider.id,
      selectedSource: provider.selectedSource.identifier,
      startIndex: widget.episodeIndex,
      altDatabases: provider.altDatabases,
      preferDubs: provider.preferDubs,
      lastWatchDuration: provider.lastWatchedDurationMap[widget.episodeIndex + 1],
      totalEpisodes: provider.data.episodes,
      rating: provider.data.rating,
      contentKind: deriveContentKind(
        databaseType: provider.data.type,
        databaseFormat: provider.data.format,
        genres: provider.data.genres.map((g) => g.toString()).toList(),
        totalEpisodes: provider.data.episodes,
      ),
    );
  }

  void _onTapQuality(Map<String, String> quality) {
    final loc = AppLocalizations.of(context);
    final title = pickTitle(widget.provider.data.title);
    String? subs = quality['subtitle'];
    subs = (subs?.isEmpty ?? true) ? null : subs;
    final mapped = jsonDecode(quality['headers'] ?? "{}");
    final headers = Map<String, String>.from(mapped).cast<String, String>();
    final episodeNum = "${widget.episodeIndex + 1}".padLeft(2, '0');
    final fileName = "$title EP $episodeNum";
    DownloadManager()
        .addDownloadTask(
          quality['url']!,
          fileName,
          customHeaders: headers,
          subtitleUrl: subs,
        )
        .onError((err, st) {
          AppNotification.error("$err");
        });
    Navigator.of(context).pop();
    AppNotification.info(loc.sssDownloadingEpisode);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final primaryList = _streams.take(_primaryCount);
    final otherList = _streams.skip(_primaryCount);
    final data = widget.provider.data;
    final episode = widget.provider.epLinks[widget.episodeIndex];
    final thumb = episode.thumbnail?.trim() ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSurface(
          padding: const EdgeInsets.all(AppSpacing.sm),
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          color: Color.alphaBlend(palette.accentSoft, palette.layer),
          border: false,
          child: Row(
            children: [
              FluentPoster(
                url: thumb.isEmpty ? data.cover : thumb,
                width: thumb.isEmpty ? 48 : 88,
                height: thumb.isEmpty ? 72 : 56,
                radius: AppRadius.sm,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pickTitle(data.title),
                      style: palette.typography.bodyStrong,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      loc.sssEpisodeNumber(widget.episodeIndex + 1),
                      style: palette.typography.bodySub,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_primaryLoading)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: palette.accent,
                backgroundColor: palette.stroke,
              ),
            ),
          ),
        if (!widget.download) ...[
          for (final s in primaryList)
            _AndroidServerTile(stream: s, onTap: () => _onTapStream(s)),
          if (otherList.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(loc.adOtherSources, style: palette.typography.subtitle),
            ),
            for (final s in otherList)
              _AndroidServerTile(stream: s, onTap: () => _onTapStream(s)),
          ],
          if (_aggregating)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: SizedBox(width: 18, height: 18, child: AppLoading()),
              ),
            ),
          if (_streams.isEmpty && !_primaryLoading && !_aggregating)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(loc.sssEmptyServers, style: palette.typography.body),
              ),
            ),
        ] else ...[
          for (final q in _qualities)
            _AndroidQualityTile(quality: q, onTap: () => _onTapQuality(q)),
          if (_qualities.isEmpty && !_primaryLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(loc.sssEmptyServers, style: palette.typography.body),
              ),
            ),
        ],
      ],
    );
  }
}

class _AndroidServerTile extends StatelessWidget {
  final VideoStream stream;
  final VoidCallback onTap;

  const _AndroidServerTile({required this.stream, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          AppIcon(
            AppIcons.playCircle,
            color: palette.accent,
            size: AppIconSize.lg,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  stream.server,
                  style: palette.typography.bodyStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  stream.quality,
                  style: palette.typography.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (stream.customHeaders != null && stream.customHeaders!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: AppIcon(
                AppIcons.lock,
                size: AppIconSize.sm,
                color: palette.textSub,
              ),
            ),
          if (stream.backup)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: FluentPill(label: loc.sssBackup),
            ),
          const SizedBox(width: 6),
          AppIcon(
            AppIcons.arrowRight01,
            color: palette.textSub,
            size: AppIconSize.inline,
          ),
        ],
      ),
    );
  }
}

class _AndroidQualityTile extends StatelessWidget {
  final Map<String, String> quality;
  final VoidCallback onTap;

  const _AndroidQualityTile({required this.quality, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          AppIcon(
            AppIcons.download01,
            color: palette.accent,
            size: AppIconSize.nav,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  quality['server'] ?? '',
                  style: palette.typography.bodyStrong,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  quality['quality'] ?? '',
                  style: palette.typography.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
