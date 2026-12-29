import 'dart:convert';
import 'dart:io';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/playerControllers/betterPlayer.dart';
import 'package:kumaanime/ui/models/playerControllers/fvp.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/android/logic/serverAggregator.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/appWrapper.dart';
import 'package:kumaanime/ui/models/widgets/sourceTile.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/ui/pages/watch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/models/sources.dart';
import 'package:provider/provider.dart';

class ServerSelectionBottomSheet extends StatefulWidget {
  final InfoProvider provider;
  final ServerSheetType type;
  final int episodeIndex;

  const ServerSelectionBottomSheet({
    super.key,
    required this.provider,
    required this.episodeIndex,
    required this.type,
  });

  @override
  State<ServerSelectionBottomSheet> createState() =>
      ServerSelectionBottomSheetState();
}

class ServerSelectionBottomSheetState
    extends State<ServerSelectionBottomSheet> {
  List<VideoStream> streamSources = [];
  List<Map<String, String>> qualities = [];

  final src = SourceManager.instance;

  Future<void> getStreams(
    InfoProvider provider, {
    bool directElseBlock = false,
  }) async {
    streamSources = [];
    if (widget.type == ServerSheetType.download && !directElseBlock) {
      try {
        await src.getDownloadSources(
          widget.provider.selectedSource.identifier,
          widget.provider.epLinks[widget.episodeIndex].episodeLink,
          (list, finished) {
            final loc = AppLocalizations.of(context);
            if (mounted)
              setState(() {
                if (finished) {
                  _isLoading = widget.type == ServerSheetType.download
                      ? true
                      : false;
                }
                streamSources =
                    streamSources +
                    list.where((item) => item.hasCompleteProvenance).toList();
                if (widget.type == ServerSheetType.download) {
                  list.where((item) => item.hasCompleteProvenance).forEach((
                    element,
                  ) async {
                    qualities.add({
                      'url': element.url,
                      'server':
                          "${element.server}  ${element.backup ? "- ${loc.sssBackup}" : ""}",
                      'quality': "${element.quality}",
                      'headers': jsonEncode(element.customHeaders),
                      'subtitle': element.subtitle ?? "",
                    });
                  });
                  if (mounted)
                    setState(() {
                      _isLoading = false;
                    });
                }
              });
          },
          dub: provider.preferDubs,
          metadata: provider.epLinks[widget.episodeIndex].metadata,
          context: provider.epLinks[widget.episodeIndex].streamContext,
        );
      } catch (err) {
        if (err is UnimplementedError) {
          getStreams(provider, directElseBlock: true);
        }
      }
    } else {
      var finishedSignaled = false;
      try {
        await src
            .getStreams(
              widget.provider.selectedSource.identifier,
              widget.provider.epLinks[widget.episodeIndex].episodeLink,
              (list, finished) {
                if (finished) finishedSignaled = true;
                final loc = AppLocalizations.of(context);
                if (mounted)
                  setState(() {
                    if (finished) {
                      if (widget.type == ServerSheetType.watch) {
                        _aggregateOtherProviders(provider);
                      } else {
                        _isLoading = true;
                      }
                    }
                    _mergeStreams(list);
                    if (widget.type == ServerSheetType.download) {
                      list.where((item) => item.hasCompleteProvenance).forEach((
                        element,
                      ) async {
                        if (element.quality == "multi-quality" ||
                            element.quality == "auto") {
                          await getQualities(element);
                        } else {
                          qualities.add({
                            'url': element.url,
                            'server':
                                "${element.server}  ${element.backup ? "- ${loc.sssBackup}" : ""}",
                            'quality': "${element.quality}",
                            'headers': jsonEncode(element.customHeaders ?? {}),
                            'subtitle': element.subtitle ?? "",
                          });
                        }
                      });
                      if (mounted)
                        setState(() {
                          _isLoading = false;
                        });
                    }
                  });
              },
              dub: provider.preferDubs,
              metadata: provider.epLinks[widget.episodeIndex].metadata,
              context: provider.epLinks[widget.episodeIndex].streamContext,
            )
            .timeout(const Duration(seconds: 25));
      } catch (err) {
        Logs.app.log("[SERVERS] primary provider failed: $err");
      }

      if (!finishedSignaled && mounted) {
        if (widget.type == ServerSheetType.watch) {
          _aggregateOtherProviders(provider);
        } else {
          setState(() => _isLoading = false);
        }
      }
    }
  }

  Future<void> getQualities(VideoStream source) async {
    final loc = AppLocalizations.of(context);
    List<Map<String, String>> mainList = [];

    final ParsedHlsMaster list =
        await parseMasterPlaylist(
          source.url,
          customHeader: source.customHeaders,
        ).catchError((e) {
          Logs.app.log("${source.server}: $e");
          return ParsedHlsMaster(audioStreams: [], qualityStreams: []);
        });
    list.qualityStreams.forEach((element) {
      final map = element.toMap();
      map['bandwidth'] = map['bandwidth']?.toString();
      map['server'] =
          "${source.server} ${source.backup ? "- ${loc.sssBackup}" : ""}";
      map['subtitle'] = source.subtitle ?? "";
      map['headers'] = jsonEncode(source.customHeaders ?? {});
      mainList.add(map.cast());
    });
    // if (mounted)
    setState(() {
      //     _isLoading = false;
      qualities = qualities + mainList;
    });
  }

  bool _aggregating = false;

  void _mergeStreams(List<VideoStream> incoming) {
    final existing = streamSources.map((e) => e.dedupKey).toSet();
    for (final stream in incoming) {
      if (stream.hasCompleteProvenance && existing.add(stream.dedupKey)) {
        streamSources.add(stream);
      }
    }
  }

  Future<void> _aggregateOtherProviders(InfoProvider provider) async {
    if (_aggregating) return;
    _aggregating = true;

    await for (final streams in aggregateServers(
      provider,
      widget.episodeIndex,
    )) {
      if (!mounted) break;
      if (streams.isEmpty) continue;
      setState(() => _mergeStreams(streams));
    }

    if (mounted) setState(() => _isLoading = false);
    _aggregating = false;
  }

  @override
  void initState() {
    super.initState();
    getStreams(widget.provider);
  }

  bool _isLoading = true;

  int? hoveredIndex;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 10,
        bottom: MediaQuery.of(context).padding.bottom,
      ),
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(bottom: 10, left: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  loc.sssSelectServer,
                  style: textStyle().copyWith(fontSize: 23),
                ),
                Text(
                  loc.sssEpisodeNumber(widget.episodeIndex + 1),
                  style: TextStyle(color: context.appColors.textSub),
                ),
              ],
            ),
          ),
          _isLoading
              ? SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (streamSources.isNotEmpty) _list(),
                      Container(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Center(
                          child: AppLoading(),
                        ),
                      ),
                    ],
                  ),
                )
              : streamSources.isNotEmpty
              ? Container(
                  height:
                      MediaQuery.of(context).orientation ==
                          Orientation.landscape
                      ? MediaQuery.of(context).size.height / 2
                      : MediaQuery.of(context).size.height / 3,
                  child: _list(),
                )
              : Container(
                  height: 100,
                  padding: EdgeInsets.only(bottom: 10, top: 20),
                  child: Center(
                    child: Text(
                      loc.sssEmptyServers,
                      style: TextStyle(fontSize: 18),
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  ListView _list() {
    final titles = widget.provider.data.title;
    final defaulTitle = titles['english'] ?? titles['romaji'] ?? "";
    final title = (currentUserSettings?.nativeTitle ?? false)
        ? titles['native'] ?? defaulTitle
        : defaulTitle;

    return widget.type == ServerSheetType.watch
        ? ListView.builder(
            padding: EdgeInsets.symmetric(
              vertical: 10,
              horizontal: Platform.isAndroid ? 10 : 15,
            ),
            shrinkWrap: true,
            itemCount: streamSources.length,
            itemBuilder: (context, index) {
              final source = streamSources[index];

              return SourceTile(
                source: source,
                onTap: () {
                  final controller = Platform.isAndroid
                      ? BetterPlayerWrapper()
                      : FvpWrapper();
                  final provider = widget.provider;
                  final navigatorState = (Platform.isWindows
                      ? AppWrapper.navKey.currentState
                      : Navigator.of(context));

                  Navigator.pop(context, true);

                  navigatorState
                      ?.push(
                        MaterialPageRoute(
                          builder: (context) => MultiProvider(
                            providers: [
                              ChangeNotifierProvider(
                                create: (context) => PlayerDataProvider(
                                  initialStreams: streamSources,
                                  initialStream: source,
                                  epLinks: provider.epLinks,
                                  showTitle: title,
                                  coverImageUrl: widget.provider.data.cover,
                                  showId: provider.id,
                                  contentId: provider.id.toString(),
                                  selectedSource:
                                      provider.selectedSource.identifier,
                                  startIndex: widget.episodeIndex,
                                  altDatabases: provider.altDatabases,
                                  preferDubs: provider.preferDubs,
                                  lastWatchDuration: provider.lastWatchedDurationMap[widget.episodeIndex + 1],
                                  totalEpisodes: provider.data.episodes,
                                  rating: provider.data.rating,
                                  contentKind: deriveContentKind(
                                    databaseType: provider.data.type,
                                    databaseFormat: provider.data.format,
                                    genres: provider.data.genres
                                        .map((g) => g.toString())
                                        .toList(),
                                    totalEpisodes: provider.data.episodes,
                                  ),
                                ),
                              ),
                              ChangeNotifierProvider(
                                create: (context) =>
                                    PlayerProvider(controller, false),
                              ),
                            ],
                            child: Watch(controller: controller),
                          ),
                        ),
                      );
                },
              );
            },
          )
        : ListView.builder(
            itemCount: qualities.length,
            shrinkWrap: true,
            itemBuilder: (BuildContext context, ind) => _DownloadTile(
              quality: qualities[ind],
              widget: widget,
              title: title,
            ),
          );
  }

  @override
  void dispose() {
    super.dispose();
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({
    required this.quality,
    required this.widget,
    required this.title,
  });

  final Map<String, String> quality;
  final ServerSelectionBottomSheet widget;
  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Container(
      margin: EdgeInsets.only(top: 10),
      child: ElevatedButton(
        onPressed: () {
          String? subs = quality['subtitle'];
          subs = (subs?.isEmpty ?? true) ? null : subs;
          // print(qualities[ind]);
          final mapped = jsonDecode(quality['headers'] ?? "{}");
          Map<String, String> headers = Map.from(mapped).cast();

          final episodeNum = "${widget.episodeIndex + 1}";

          final fileName = "${title} EP ${episodeNum.padLeft(2, '0')}";
          final streamLink = quality['url']!;
          // print(streamLink);

          DownloadManager()
              .addDownloadTask(
                streamLink,
                fileName,
                customHeaders: headers,
                subtitleUrl: subs,
              )
              .onError((err, st) {
                print(err);
                print(st);
                AppNotification.error("$err");
              });
          final message = AppLocalizations.of(context).sssDownloadingEpisode;
          Navigator.of(context).pop();
          AppNotification.info(message);
        },
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: palette.layer,
          padding: EdgeInsets.only(top: 10, bottom: 10, left: 20, right: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "${quality['server']}",
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 18,
                        ),
                      ),
                      Text(
                        "${quality['quality']}",
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
