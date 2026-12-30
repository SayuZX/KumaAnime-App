import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/watch_launch.dart';
import 'package:kumaanime/features/player/controls/player_chrome_frame.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/database/anilist/login.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/handler/syncHandler.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/bookmarks.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/player/desktopControls/pipMode.dart';
import 'package:kumaanime/ui/models/widgets/player/squigglySlider.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/ui/models/bottomSheets/audioOutputSheet.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:kumaanime/ui/models/bottomSheets/subtitleSelectorSheet.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

class DesktopControls extends StatefulWidget {
  const DesktopControls({super.key});

  @override
  State<DesktopControls> createState() => _DesktopControlsState();
}

class _DesktopControlsState extends State<DesktopControls> {
  bool _isBookmarked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkBookmarkStatus();
    });
  }

  Future<void> _checkBookmarkStatus() async {
    try {
      final dp = context.read<PlayerDataProvider>();
      final id = dp.showId;
      final loggedIn = await AniListLogin().isAnilistLoggedIn();
      if (loggedIn) {
        final username = storedUserData?.name;
        if (username != null) {
          final list = await AnilistQueries().getUserAnimeList(
            username,
            status: MediaStatus.PLANNING,
          );
          if (list.isNotEmpty) {
            final exists = list[0].list.any((item) => item.id == id);
            if (mounted) setState(() => _isBookmarked = exists);
          }
        }
      } else {
        final exists = await isLocalBookmarked(id);
        if (mounted) setState(() => _isBookmarked = exists);
      }
    } catch (_) {}
  }

  Future<void> _toggleBookmark() async {
    try {
      final dp = context.read<PlayerDataProvider>();
      final id = dp.showId;
      final title = dp.showTitle;
      final cover = dp.coverImageUrl ?? '';
      final totalEpisodes = dp.epLinks.length;

      final loggedIn = await AniListLogin().isAnilistLoggedIn();
      if (loggedIn) {
        final newStatus = _isBookmarked ? null : MediaStatus.PLANNING;
        await SyncHandler().mutateAnimeList(
          id: id,
          status: newStatus,
          otherIds: dp.altDatabases,
        );
        if (mounted) {
          setState(() => _isBookmarked = !_isBookmarked);
          AppNotification.success(
            _isBookmarked
                ? "Added to watchlist (AniList)"
                : "Removed from watchlist (AniList)",
          );
        }
      } else {
        await toggleLocalBookmark(
          id,
          title,
          cover,
          totalEpisodes: totalEpisodes,
        );
        final exists = await isLocalBookmarked(id);
        if (mounted) {
          setState(() => _isBookmarked = exists);
          AppNotification.success(
            _isBookmarked
                ? "Added to local bookmarks"
                : "Removed from local bookmarks",
          );
        }
      }
    } catch (_) {
      AppNotification.error("Failed to update watchlist");
    }
  }

  late PlayerProvider provider;
  late PlayerDataProvider dataProvider;

  final _fn = FocusNode();

  void keyListener(KeyEvent key) async {
    if (key is KeyUpEvent) return;
    switch (key.logicalKey) {
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.mediaPlayPause:
        {
          await provider.togglePlayback();
          break;
        }
      case LogicalKeyboardKey.mediaPlay:
        await provider.play();
        break;
      case LogicalKeyboardKey.mediaPause:
        provider.controller.pause();
        break;
      case LogicalKeyboardKey.f11:
        {
          final tp = context.read<AppProvider>();
          tp.setFullScreen(!tp.isFullScreen);
          break;
        }

      // Seeking
      case LogicalKeyboardKey.arrowLeft:
        {
          await provider.fastForward(
            -(currentUserSettings?.skipDuration ?? 15),
          );
          break;
        }
      case LogicalKeyboardKey.arrowRight:
        {
          await provider.fastForward((currentUserSettings?.skipDuration ?? 15));
          break;
        }

      // Volume controls
      case LogicalKeyboardKey.keyM:
        _toggleMute();
        break;
      case LogicalKeyboardKey.arrowUp:
        {
          final vol = provider.state.volume + 0.2;
          _setVolume(vol.clamp(0, 1));
          break;
        }
      case LogicalKeyboardKey.arrowDown:
        {
          final vol = provider.state.volume - 0.2;
          _setVolume(vol.clamp(0, 1));
          break;
        }
    }
  }

  double restorableVolume = 0;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    provider = context.watch<PlayerProvider>();
    dataProvider = context.read<PlayerDataProvider>();
    final episodeIndex = context.select<PlayerDataProvider, int>((data) => data.state.currentEpIndex);
    final loc = AppLocalizations.of(context);

    if (provider.state.pip) {
      return PipUi(playerProvider: provider, dataProvider: dataProvider);
    }

    final fullScreen = context.select<AppProvider, bool>(
      (app) => app.isFullScreen,
    );
    final movie =
        dataProvider.contentKind == ContentKind.movie &&
        dataProvider.epLinks.length <= 1;
    final playing = provider.controller.isPlaying ?? false;
    return KeyboardListener(
      focusNode: _fn,
      onKeyEvent: keyListener,
      autofocus: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 680;
          final episode = dataProvider.epLinks.elementAtOrNull(episodeIndex);
          final label = movie
              ? loc.tcMovieLabel
              : loc.dcEpisodeNumber(
                  episode?.episodeNumber ?? episodeIndex + 1,
                );
          return PlayerChromeFrame(
                top: (layout) => Row(
                  children: [
                    _control(
                      AppIcons.arrowDown01,
                      loc.imGoBack,
                      () {
                        if (fullScreen) {
                          context.read<AppProvider>().setFullScreen(false);
                        } else {
                          Navigator.maybePop(context);
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(child: Text(
                            dataProvider.showTitle,
                            style: palette.typography.subtitle.copyWith(
                              color: Colors.white,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          )),
                          if (!layout.compact)
                            Flexible(child: Text(
                              [
                                label,
                                if ((episode?.episodeTitle ?? '').isNotEmpty)
                                  episode!.episodeTitle!,
                              ].join('  ·  '),
                              style: palette.typography.caption.copyWith(
                                color: Colors.white70,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            )),
                        ],
                      ),
                    ),
                    if (!provider.isOffline && layout.width >= 240)
                      WatchLaunch(title: dataProvider.showTitle, pause: () async {
                        provider.cancelAutoNext();
                        if (fullScreen) context.read<AppProvider>().setFullScreen(false);
                        await provider.controller.pause();
                      }),
                    if (layout.width >= 210) _control(
                      _isBookmarked
                          ? AppIcons.bookmarkCheck01
                          : AppIcons.bookmarkAdd01,
                      loc.libWatchlist,
                      _toggleBookmark,
                      selected: _isBookmarked,
                    ),
                    _control(
                      AppIcons.slidersHorizontal,
                      loc.tcPlayerSettings,
                      () => _openPanel(0),
                    ),
                  ],
                ),
                center: (layout) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!movie)
                            _control(
                              AppIcons.previous,
                              episodeIndex == 0
                                  ? loc.dcAlreadyFirstEpisode
                                  : loc.dcEpisodeNumber(episodeIndex),
                              () {
                                if (episodeIndex == 0)
                                  return AppNotification.info(
                                    loc.dcAlreadyFirstEpisode,
                                  );
                                provider.changeEpisode(episodeIndex - 1);
                              },
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Stack(alignment: Alignment.center, children: [
                              IconButton.filled(
                              tooltip: playing ? loc.dlPause : loc.pcPlayNow,
                              style: IconButton.styleFrom(
                                fixedSize: Size.square(compact ? 56 : 72),
                                foregroundColor: palette.onAccent,
                                backgroundColor: palette.accent,
                              ),
                              onPressed: provider.togglePlayback,
                              icon: Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: compact ? 32 : 40,
                              ),
                            ),
                            if (provider.state.playerState == PlayerState.buffering)
                              Positioned.fill(child: IgnorePointer(child: CircularProgressIndicator(color: palette.onAccent))),
                            ]),
                          ),
                          if (!movie)
                            _control(
                              AppIcons.next,
                              episodeIndex + 1 >= dataProvider.epLinks.length
                                  ? loc.dcAlreadyFinalEpisode
                                  : loc.dcEpisodeNumber(episodeIndex + 2),
                              () {
                                if (episodeIndex + 1 >= dataProvider.epLinks.length) {
                                  return AppNotification.info(
                                    loc.dcAlreadyFinalEpisode,
                                  );
                                }
                                provider.changeEpisode(episodeIndex + 1);
                              },
                            ),
                        ],
                      ),
                bottom: (layout) {
                  final toggle = _control(
                    fullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                    '${loc.pbScreenOrientation} (F11)',
                    () => context.read<AppProvider>().setFullScreen(!fullScreen),
                  );
                  return Column(children: [
                SizedBox(
                  height: 48,
                  child: Consumer<PlayerDataProvider>(
                    builder: (context, data, _) {
                      final state = data.state;
                      Widget timestamp(String value) => SizedBox(
                        width: 64,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(value, style: palette.typography.caption.copyWith(color: Colors.white)),
                        ),
                      );
                      return Row(children: [
                        if (layout.width > 260) timestamp(state.currentTimeStamp),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: SizedBox(
                              height: 48,
                              child: StyledSeekBar(
                                style: seekbarStyleFromString(currentUserSettings?.seekbarStyle),
                                value: state.sliderValue.toDouble(),
                                max: (provider.controller.duration ?? 0) / 1000,
                                secondaryValue: provider.controller.buffered?.toDouble(),
                                activeColor: palette.accent,
                                isPlaying: playing,
                                onChanged: (value) => data.updateSliderValue(value.round()),
                                onChangeEnd: (value) => provider.seekTo(
                                  Duration(milliseconds: (value * 1000).round()),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (layout.width > 310) timestamp(state.maxTimeStamp),
                        if (layout.compact) toggle,
                      ]);
                    },
                  ),
                ),
                if (!layout.compact) Expanded(child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _control(
                              provider.state.volume == 0
                                  ? AppIcons.volumeOff
                                  : provider.state.volume < .5
                                  ? AppIcons.volumeLow
                                  : AppIcons.volumeHigh,
                              provider.state.volume == 0
                                  ? loc.msgUnmute
                                  : loc.audioMute,
                              _toggleMute,
                            ),
                            SizedBox(
                              width: 108,
                              child: Slider(
                                value: provider.state.volume.clamp(0.0, 1.0),
                                activeColor: palette.accent,
                                inactiveColor: Colors.white30,
                                semanticFormatterCallback: (value) =>
                                    '${loc.pcVolume} ${(value * 100).round()}%',
                                onChanged: _setVolume,
                              ),
                            ),
                            _control(
                              AppIcons.tv01,
                              loc.pcQuality,
                              () => _openPanel(0),
                            ),
                            _control(
                              AppIcons.database,
                              loc.pcServers,
                              () => _openPanel(1),
                            ),
                            if (!movie)
                              _control(
                                AppIcons.listView,
                                loc.pcEpisodes,
                                () => _openPanel(2),
                              ),
                            _control(
                              AppIcons.subtitle,
                              loc.pcSubtitles,
                              _subtitles,
                              selected: provider.state.showSubs,
                            ),
                            _control(
                              AppIcons.headphones,
                              loc.audioToolTip,
                              () => AudioOutputSheet.show(context),
                            ),
                            _control(
                              Icons.picture_in_picture_alt_rounded,
                              loc.pcPip,
                              () => provider.setPip(!provider.state.pip),
                            ),
                          ],
                        ),
                      ),
                    ),
                    toggle,
                  ],
                )),
              ]);
            },
          );
        },
      ),
    );
  }

  Widget _control(
    Object icon,
    String label,
    VoidCallback onPressed, {
    bool selected = false,
  }) {
    return IconButton(
      tooltip: label,
      onPressed: onPressed,
      isSelected: selected,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(48),
        hoverColor: Colors.white12,
      ),
      icon: AppIcon(
        icon,
        size: AppIconSize.nav,
        color: selected ? AppTokens.accent : Colors.white,
      ),
    );
  }

  void _toggleMute() {
    if (provider.state.volume > 0) {
      restorableVolume = provider.state.volume;
      _setVolume(0);
    } else {
      _setVolume(restorableVolume > 0 ? restorableVolume : 1);
    }
  }

  void _setVolume(double value) {
    provider.updateVolume(value);
    context.read<AudioProvider>().setVolume(value);
  }

  void _subtitles() {
    final controller = context.read<SubtitleController>();
    final state = dataProvider.state;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SubtitleSelectorSheet(
        controller: controller,
        playerProvider: provider,
        headers: state.currentStream.customHeaders,
        episodeNumber:
            dataProvider.epLinks
                .elementAtOrNull(state.currentEpIndex)
                ?.episodeNumber ??
            0,
        onSettingsChanged: dataProvider.initSubsettings,
      ),
    );
  }

  void _openPanel(int tab) {
    showDialog<void>(
      context: context,
      useRootNavigator: false,
      builder: (_) => sideBox(initialIndex: tab),
    );
  }

  Widget sideBox({int initialIndex = 0}) {
    final loc = AppLocalizations.of(context);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.centerRight,
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: AppTokens.sheet,
      child: SizedBox(
        width: 440,
        height: 580,
        child: DefaultTabController(
          length: 3,
          initialIndex: initialIndex,
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      loc.tcPlayerSettings,
                      style: AppTypography.subtitle,
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorColor: AppTokens.accent,
                labelColor: AppTokens.text,
                unselectedLabelColor: AppTokens.textSub,
                tabs: [
                  Tab(text: loc.dcQualities),
                  Tab(text: loc.dcServers),
                  Tab(text: loc.dcEpisodes),
                ],
              ),
              Expanded(
                child: StatefulBuilder(
                  builder: (context, update) {
                    final state = dataProvider.state;
                    return TabBarView(
                      children: [
                        ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: state.qualities.length,
                          itemBuilder: (context, i) {
                            final item = state.qualities[i];
                            return AppSheetOption(
                              label: item.quality,
                              description: item.resolution == 'default'
                                  ? null
                                  : item.resolution,
                              selected: item.url == state.currentQuality.url,
                              onTap: () async {
                                try {
                                  await provider.setQuality(
                                    item,
                                    dataProvider: dataProvider,
                                  );
                                  if (context.mounted) update(() {});
                                } catch (_) {
                                  if (mounted)
                                    AppNotification.error(loc.langStreamFailed);
                                }
                              },
                            );
                          },
                        ),
                        ListView.builder(
                          padding: const EdgeInsets.all(12),
                          itemCount: state.streams.length,
                          itemBuilder: (context, i) {
                            final stream = state.streams[i];
                            final selected =
                                stream.server == state.currentStream.server &&
                                stream.url == state.currentStream.url;
                            return AppSheetOption(
                              label: stream.server,
                              description: stream.quality,
                              selected: selected,
                              onTap: () async {
                                if (selected) return;
                                try {
                                  await provider.changeServer(stream);
                                  if (context.mounted) update(() {});
                                } catch (_) {
                                  if (mounted)
                                    AppNotification.error(loc.watchPlaybackFailed);
                                }
                              },
                            );
                          },
                        ),
                        GridView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: dataProvider.epLinks.length,
                          gridDelegate:
                              SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent:
                                    MediaQuery.textScalerOf(context).scale(48) +
                                    48,
                                mainAxisExtent:
                                    MediaQuery.textScalerOf(context).scale(20) +
                                    32,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                          itemBuilder: (context, i) => EpisodeButton(
                            number: dataProvider.epLinks[i].episodeNumber,
                            selected: i == state.currentEpIndex,
                            onPressed: () {
                              Navigator.pop(context);
                              if (i != state.currentEpIndex)
                                provider.changeEpisode(i);
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _fn.dispose();
    super.dispose();
  }
}
