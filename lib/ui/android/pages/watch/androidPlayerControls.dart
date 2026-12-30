import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:open_file/open_file.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/systemBars.dart' show openCastSettings;
import 'package:kumaanime/features/nchat/chat_info/widgets/media/file_open.dart' show inspectAttachment;
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/services/subtitleLabels.dart';
import 'package:kumaanime/ui/android/kit/androidAudioFxPanel.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/watch_launch.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/features/player/services/watch_playback_policy.dart';
import 'package:kumaanime/ui/android/pages/settings/androidPlaybackPage.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitle.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/detailHero.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart'
    show getFormattedTime, streamQualityRank;
import 'package:kumaanime/ui/models/widgets/player/squigglySlider.dart';

class AndroidPlayerControls extends StatefulWidget {
  const AndroidPlayerControls({super.key});

  @override
  State<AndroidPlayerControls> createState() => _AndroidPlayerControlsState();
}

class _AndroidPlayerControlsState extends State<AndroidPlayerControls> {
  final FocusNode _fn = FocusNode();

  @override
  void dispose() {
    _fn.dispose();
    _scrubSeconds.dispose();
    super.dispose();
  }

  late PlayerProvider pp;
  late PlayerDataProvider dp;
  late AppLocalizations loc;
  late SubtitleController subs;

  int get _skip => currentUserSettings?.skipDuration ?? 10;

  TextStyle get _overlayText => TextStyle(
    color: AppTokens.overlayIcon,
    fontWeight: FontWeight.w600,
    fontSize: 13,
  );

  void _keyListenerEvent(KeyEvent event) {
    if (event is KeyUpEvent || dp.state.controlsLocked) return;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.mediaPlayPause:
        _togglePlayback();
        break;
      case LogicalKeyboardKey.mediaPause:
        pp.controller.pause();
        break;
      case LogicalKeyboardKey.mediaPlay:
        pp.play();
        break;
      case LogicalKeyboardKey.mediaTrackNext:
        if (dp.state.currentEpIndex + 1 >= dp.epLinks.length) return;
        pp.playPreloadedEpisode(dp);
        break;
      case LogicalKeyboardKey.mediaTrackPrevious:
        if (dp.state.currentEpIndex == 0) return;
        pp.changeEpisode(dp.state.currentEpIndex - 1);
        break;
      case LogicalKeyboardKey.mediaFastForward:
        pp.fastForward(_skip);
        break;
      case LogicalKeyboardKey.mediaRewind:
        pp.fastForward(-_skip);
        break;
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.arrowDown:
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.arrowRight:
        if (!pp.state.controlsVisible) pp.toggleControlsVisibility();
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    pp = context.read<PlayerProvider>();
    context.select<PlayerProvider, Object>(
      (player) => (
        player,
        player.fullscreen,
        player.state.playerState,
        player.state.showSubs,
        player.autoNextCancelled,
        player.controller.isPlaying,
      ),
    );
    dp = context.read<PlayerDataProvider>();
    final (locked, _, countdown, _) = context
        .select<PlayerDataProvider, (bool, int, int?, int)>(
          (data) => (
            data.state.controlsLocked,
            data.state.currentEpIndex,
            autoNextCountdownSeconds(
              data,
              pp,
              pp.controller.duration ?? 0,
              pp.controller.position ?? 0,
            ),
            _skip,
          ),
        );
    loc = AppLocalizations.of(context);
    subs = context.read<SubtitleController>();

    return KeyboardListener(
      focusNode: _fn,
      autofocus: true,
      onKeyEvent: _keyListenerEvent,
      child: locked
          ? _lockedControls()
          : PlayerChromeFrame(
              top: (layout) => _topRow(layout, countdown),
              center: _centerControls,
              bottom: (layout) => Consumer<PlayerDataProvider>(
                child: layout.compact ? null : _actionStrip(),
                builder: (_, data, actions) =>
                    _bottomSection(layout, data.state, actions),
              ),
            ),
    );
  }

  Widget _lockedControls() {
    return SafeArea(
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: NovaGlassPill(
            icon: Icons.lock_open_rounded,
            label: loc.pcUnlock,
            accentFill: true,
            onTap: () => dp.toggleControlsLock(),
          ),
        ),
      ),
    );
  }

  bool get _isMovie =>
      dp.contentKind == ContentKind.movie && dp.epLinks.length <= 1;

  String _entryLabel(int index) => _isMovie
      ? loc.tcMovieLabel
      : loc.tcEpisodeNumber(
          dp.epLinks.elementAtOrNull(index)?.episodeNumber ?? index + 1,
        );

  String _episodeTitle() {
    final i = dp.state.currentEpIndex;
    if (pp.isOffline) return _entryLabel(i);
    final title = dp.epLinks.elementAtOrNull(i)?.episodeTitle;
    return (title == null || title.isEmpty) ? _entryLabel(i) : title;
  }

  Widget _topRow(PlayerChromeLayout layout, int? countdown) {
    final isMini = layout.compact;
    final episode = _episodeTitle();
    final showSubtitle =
        !isMini && MediaQuery.textScalerOf(context).scale(14) <= 18;
    final narrow = layout.width < 340;
    final next = countdown != null;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          AppIconButton(
            icon: AppIcons.arrowDown01,
            tooltip: pp.fullscreen ? loc.nvpMinimize : loc.imGoBack,
            color: AppTokens.overlayIcon,
            size: 48,
            onPressed: () {
              if (pp.fullscreen) {
                pp.setFullscreen(false);
              } else {
                Navigator.maybePop(context);
              }
            },
          ),
          if (countdown != null)
            Expanded(child: _autoNextCard(countdown))
          else
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Text(
                      isMini ? episode : dp.showTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: AppTokens.overlayIcon,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (showSubtitle)
                    Text(
                      episode,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: Colors.white70,
                      ),
                    ),
                ],
              ),
            ),
          if (!next && !pp.isOffline && layout.width >= 212)
            WatchLaunch(title: dp.showTitle, pause: () async {
              pp.cancelAutoNext();
              pp.setFullscreen(false);
              await pp.controller.pause();
            }),
          if (kDebugMode && layout.width >= 440 && !next)
            AppIconButton(
              icon: AppIcons.informationCircle,
              tooltip: loc.imInfo,
              color: AppTokens.overlayIcon,
              onPressed: _showDebugDialog,
            ),
          if (isMini || narrow || next)
            IconButton(
              tooltip: loc.showMore,
              icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
              onPressed: _showActions,
            ),
          if (!narrow && !next)
            AppIconButton(
              icon: AppIcons.settings02,
              tooltip: loc.tcPlayerSettings,
              color: AppTokens.overlayIcon,
              onPressed: _openPlaybackSettings,
            ),
          if (layout.width >= 248 && !next)
            AppIconButton(
              icon: AppIcons.lock,
              tooltip: loc.nvpLock,
              color: AppTokens.overlayIcon,
              onPressed: () => dp.toggleControlsLock(),
            ),
        ],
      ),
    );
  }

  void _showDebugDialog() {
    final s = dp.state;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTokens.scrim.withValues(alpha: 0.95),
        title: Text(
          'VideoStream info',
          style: TextStyle(color: AppTokens.accent),
        ),
        content: Text(
          'Resolution: ${s.currentQuality.resolution}\n'
          'Server: ${s.currentStream.server}${s.currentStream.backup ? ' (backup)' : ''}\n'
          'Quality: ${s.currentQuality.quality}\n'
          'Bandwidth: ${s.currentQuality.bandwidth ?? 'N/A'}',
          style: TextStyle(color: AppTokens.overlayIcon),
        ),
      ),
    );
  }

  void _restoreChromeAfterSheet() {
    if (mounted) dp.initSubsettings();
  }

  void _openPlaybackSettings() {
    AndroidRoutes.push(
      context,
      const AndroidPlaybackPage(fromWatchPage: true),
    ).then((_) => _restoreChromeAfterSheet());
  }

  Widget _centerControls(PlayerChromeLayout layout) {
    final isMini = layout.compact;
    final episodes = !_isMovie && dp.epLinks.length > 1 && layout.width >= 288;
    final double side = isMini ? 48 : 56;
    final double iconSize = isMini ? 24 : 30;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (episodes)
          AppIconButton(
            icon: AppIcons.previous,
            tooltip: dp.state.currentEpIndex == 0
                ? loc.mcAlreadyFirstEpisode
                : _entryLabel(dp.state.currentEpIndex - 1),
            color: AppTokens.overlayIcon,
            size: side,
            iconSize: iconSize,
            onPressed: () {
              if (dp.state.currentEpIndex == 0) {
                AppNotification.info(loc.mcAlreadyFirstEpisode);
                return;
              }
              pp.changeEpisode(dp.state.currentEpIndex - 1);
            },
          ),
        if (layout.width >= 176) _seekButton(-_skip, side),
        _playPauseButton(isMini),
        if (layout.width >= 176) _seekButton(_skip, side),
        if (episodes)
          AppIconButton(
            icon: AppIcons.next,
            tooltip: dp.state.currentEpIndex + 1 >= dp.epLinks.length
                ? loc.mcAlreadyFinalEpisode
                : _entryLabel(dp.state.currentEpIndex + 1),
            color: AppTokens.overlayIcon,
            size: side,
            iconSize: iconSize,
            onPressed: () {
              if (dp.state.currentEpIndex + 1 == dp.epLinks.length) {
                AppNotification.info(loc.mcAlreadyFinalEpisode);
                return;
              }
              pp.changeEpisode(dp.state.currentEpIndex + 1);
            },
          ),
      ],
    );
  }

  Widget _seekButton(int seconds, double side) {
    final label = seconds > 0
        ? loc.nvpForward(seconds)
        : loc.nvpRewind(-seconds);
    return Tooltip(
      message: label,
      child: AppPressable(
        onTap: () => pp.fastForward(seconds),
        semanticsLabel: label,
        pressedScale: 0.93,
        color: const Color(0xCC12161E),
        pressedColor: const Color(0xE6222834),
        borderColor: Colors.white.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        constraints: BoxConstraints.tightFor(width: side, height: side),
        child: Center(
          child: Icon(seekIcon(seconds), size: side * .56, color: Colors.white),
        ),
      ),
    );
  }

  void _togglePlayback() => pp.togglePlayback();

  Widget _playPauseButton(bool isMini) {
    final buffering = pp.state.playerState == PlayerState.buffering;
    final playing = pp.controller.isPlaying == true;
    final size = isMini ? 56.0 : 68.0;
    final tooltip = playing ? loc.dlPause : loc.pcPlayNow;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isMini ? 8 : 16),
      child: Tooltip(
        message: tooltip,
        child: AppPressable(
          onTap: _togglePlayback,
          semanticsLabel: tooltip,
          pressedScale: 0.93,
          color: AppTokens.accent,
          disabledColor: AppTokens.accent,
          pressedColor: Color.alphaBlend(
            Colors.black.withValues(alpha: 0.16),
            AppTokens.accent,
          ),
          shape: const CircleBorder(),
          constraints: BoxConstraints.tightFor(width: size, height: size),
          splashColor: AppTokens.onAccent.withValues(alpha: 0.18),
          child: Stack(
            alignment: Alignment.center,
            children: [
              NovaPlayPauseGlyph(
                isPlaying: playing,
                size: isMini ? 30 : 38,
                color: AppTokens.onAccent,
              ),
              if (buffering)
                Positioned.fill(
                  child: CircularProgressIndicator(
                    color: AppTokens.onAccent,
                    semanticsLabel: loc.langLoadingStream,
                    strokeWidth: 2,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  final _scrubSeconds = ValueNotifier<int?>(null);

  Widget _bottomSection(
    PlayerChromeLayout layout,
    PlayerDataProviderState state,
    Widget? actions,
  ) {
    final mini = layout.compact;
    final width = layout.width;
    final showMega =
        (currentUserSettings?.enableMegaSkip ?? true) && width >= 280;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!mini) SizedBox(height: 48, child: _seekBar()),
        SizedBox(
          height: 48,
          child: Row(
            children: [
              if (width >= 200)
                SizedBox(
                  width: mini && width < 420 ? 54 : 120,
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: ValueListenableBuilder<int?>(
                      valueListenable: _scrubSeconds,
                      builder: (_, seconds, _) {
                        final elapsed = seconds == null
                            ? state.currentTimeStamp
                            : getFormattedTime(seconds);
                        return Text(
                          mini && width < 420
                              ? elapsed
                              : '$elapsed / ${state.maxTimeStamp}',
                          style: _overlayText,
                        );
                      },
                    ),
                  ),
                ),
              Expanded(
                child: actions ?? SizedBox(height: 48, child: _seekBar()),
              ),
              if (showMega)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: SizedBox(
                    width: width < 380 ? 48 : 112,
                    child: _megaSkipPill(iconOnly: width < 380),
                  ),
                ),
              _fullscreenButton(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _seekBar() {
    return StyledSeekBar(
      style: seekbarStyleFromString(currentUserSettings?.seekbarStyle),
      value: dp.state.sliderValue.toDouble(),
      max: (pp.controller.duration ?? 0) / 1000,
      secondaryValue: pp.controller.buffered?.toDouble(),
      isPlaying: pp.state.playerState == PlayerState.playing,
      showThumb: true,
      activeColor: AppTokens.accent,
      onChanged: (value) => _scrubSeconds.value = value.round(),
      onChangeCancel: () => _scrubSeconds.value = null,
      onChangeEnd: (value) {
        _scrubSeconds.value = null;
        pp.seekTo(Duration(milliseconds: (value * 1000).round()));
      },
    );
  }

  Widget _megaSkipPill({required bool iconOnly}) {
    final mega = currentUserSettings?.megaSkipDuration ?? 85;
    final posInSec = ((pp.controller.position ?? 0) / 1000).toInt();
    final op = dp.state.opSkip;
    final ed = dp.state.edSkip;
    final isAtOp = op != null && posInSec >= op.start && posInSec <= op.end;
    final isAtEd = ed != null && posInSec >= ed.start && posInSec <= ed.end;
    final label = isAtOp
        ? loc.mcSkipOp
        : isAtEd
        ? loc.mcSkipEd
        : loc.mcMegaSkipSeconds(mega);
    return Material(
      color: AppTokens.scrim,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: AppTokens.accent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () {
          pp.fastForward(
            isAtOp
                ? op.end - posInSec
                : isAtEd
                ? ed.end - posInSec
                : mega,
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!iconOnly)
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _overlayText,
                  ),
                ),
              if (!iconOnly) const SizedBox(width: 4),
              Icon(
                Icons.fast_forward_rounded,
                semanticLabel: iconOnly ? label : null,
                color: AppTokens.overlayIcon,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fullscreenButton() {
    return AppIconButton(
      icon: pp.fullscreen
          ? Icons.fullscreen_exit_rounded
          : Icons.fullscreen_rounded,
      tooltip: pp.fullscreen ? loc.nvpExitScreen : loc.nvpScreen,
      color: AppTokens.overlayIcon,
      size: 48,
      iconSize: AppIconSize.lg,
      onPressed: () => pp.setFullscreen(!pp.fullscreen),
    );
  }

  Future<void> _enterPip() async {
    final entered = await pp.setPip(true);
    if (mounted && !entered)
      AppNotification.warning('${loc.pcPip}: ${loc.stateErrorGeneric}');
  }

  bool _openingOutput = false;

  Future<void> _castScreen() async {
    if (_openingOutput) return;
    _openingOutput = true;
    try {
      if (!await openCastSettings() && mounted) AppNotification.warning(loc.pcCastUnavailable);
    } finally {
      _openingOutput = false;
    }
  }

  Future<void> _openExternalPlayer() async {
    if (_openingOutput || !pp.isOffline) return;
    final player = pp;
    final controller = player.controller;
    final source = dp.state.currentStream.url;
    bool current() => mounted && pp == player && player.isOffline && !player.playbackFailed &&
        controller.activeMediaUrl == source && dp.state.currentStream.url == source && !dp.state.controlsLocked;
    if (!current() || !path.isAbsolute(source) || controller.isInitialized != true) {
      AppNotification.warning(loc.ncmOpenFailed);
      return;
    }
    _openingOutput = true;
    var resume = false;
    try {
      final ext = path.extension(source).toLowerCase();
      final info = const {'.mp4', '.m4v', '.mkv', '.webm', '.mov', '.3gp', '.avi'}.contains(ext)
          ? await inspectAttachment(File(source), ext.substring(1)) : null;
      if (!current()) return;
      if (info == null || !info.mime.startsWith('video/')) {
        AppNotification.warning(loc.ncmUnsafeFile);
        return;
      }
      resume = controller.isPlaying == true;
      if (resume) await controller.pause();
      if (!current()) return;
      final result = await OpenFile.open(source, type: info.mime);
      if (result.type == ResultType.done) return;
    } on Exception {
      // The Android intent may have no eligible handler or file grant.
    } finally {
      _openingOutput = false;
    }
    if (!current()) return;
    AppNotification.error(loc.ncmOpenFailed);
    if (resume) await player.play();
  }

  List<(Object, String, VoidCallback)> get _actions => [
    (AppIcons.hdd, loc.pcQuality, _openQualitySheet),
    (AppIcons.serverStack01, loc.pcServers, _openServersSheet),
    if (!_isMovie) (AppIcons.listView, loc.pcEpisodes, _openEpisodesSheet),
    (
      pp.state.showSubs ? AppIcons.closedCaption : AppIcons.subtitle,
      loc.pcSubtitles,
      _openSubtitlesSheet,
    ),
    (AppIcons.timer01, loc.pcSpeed, _openSpeedSheet),
    (AppIcons.audioWave01, loc.pcAudioFx, _openAudioFxSheet),
    (AppIcons.pictureInPictureOn, loc.pcPip, _enterPip),
    (Icons.cast_rounded, loc.pcCastSettings, _castScreen),
    if (pp.isOffline) (AppIcons.arrowUpRight01, loc.pcExternalPlayer, _openExternalPlayer),
    (AppIcons.fitToScreen, loc.pcFit, _openFitSheet),
  ];

  Future<void> _showActions() async {
    final action = await AppBottomSheet.show<VoidCallback>(
      context,
      title: loc.tcPlayerSettings,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (icon, label, onTap) in [
            ..._actions,
            (AppIcons.settings02, loc.tcPlayerSettings, _openPlaybackSettings),
            (AppIcons.lock, loc.nvpLock, () => dp.toggleControlsLock()),
          ])
            AppSheetOption(
              icon: icon,
              label: label,
              selected: false,
              onTap: () => Navigator.pop(context, onTap),
            ),
        ],
      ),
    );
    if (mounted) action?.call();
  }

  Widget _actionStrip() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (icon, label, onTap) in _actions)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: AppTokens.overlayIcon,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: onTap,
              icon: AppIcon(
                icon,
                color: AppTokens.overlayIcon,
                size: AppIconSize.inline,
              ),
              label: Text(label, style: _overlayText),
            ),
        ],
      ),
    );
  }

  /// A media playlist (no `#EXT-X-STREAM-INF`) yields a single entry, which is
  /// what lk21/film servers return. In that case the real choice the user has
  /// is between the resolved servers, so offer those instead of one dead row.
  bool get _qualityFromServers =>
      dp.state.qualities.length <= 1 && dp.state.streams.length > 1;

  void _openQualitySheet() {
    if (_qualityFromServers) {
      _openStreamQualitySheet();
      return;
    }
    AppBottomSheet.show(
      context,
      title: loc.pcQuality,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: dp.state.qualities
            .map(
              (q) => AppSheetOption(
                label: q.quality,
                description: q.resolution == 'default' ? null : q.resolution,
                selected: q.url == dp.state.currentQuality.url,
                onTap: () async {
                  Navigator.pop(context);
                  try {
                    await pp.setQuality(q, dataProvider: dp);
                  } catch (_) {
                    if (mounted) AppNotification.error(loc.langStreamFailed);
                  }
                },
              ),
            )
            .toList(),
      ),
    );
  }

  /// Qualities sourced from the stream list itself, sorted best-first so the
  /// highest available resolution is the obvious pick.
  void _openStreamQualitySheet() {
    final streams = [...dp.state.streams];
    streams.sort(
      (a, b) =>
          streamQualityRank(b.quality).compareTo(streamQualityRank(a.quality)),
    );

    AppBottomSheet.show(
      context,
      title: loc.pcQuality,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: streams
            .map(
              (s) => AppSheetOption(
                label: s.quality,
                description: s.server.toUpperCase(),
                selected: s.url == dp.state.currentStream.url,
                onTap: () {
                  Navigator.pop(context);
                  if (s.url == dp.state.currentStream.url) return;
                  pp.changeServer(s);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  void _openServersSheet() {
    AppBottomSheet.show(
      context,
      title: loc.pcServers,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: dp.state.streams
            .map(
              (s) => AppSheetOption(
                label: s.server,
                description: s.quality,
                selected:
                    s.url == dp.state.currentStream.url &&
                    s.server == dp.state.currentStream.server,
                trailing: s.backup ? FluentPill(label: loc.ccBackup) : null,
                onTap: () {
                  Navigator.pop(context);
                  pp.changeServer(s);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  void _openEpisodesSheet() {
    AppBottomSheet.show(
      context,
      title: loc.pcEpisodes,
      scrollable: false,
      child: GridView.builder(
        shrinkWrap: true,
        itemCount: dp.epLinks.length,
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: MediaQuery.textScalerOf(context).scale(48) + 48,
          mainAxisExtent: MediaQuery.textScalerOf(context).scale(20) + 32,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemBuilder: (context, i) => EpisodeButton(
          number: dp.epLinks[i].episodeNumber,
          selected: i == dp.state.currentEpIndex,
          onPressed: () {
            Navigator.pop(context);
            if (i != dp.state.currentEpIndex) pp.changeEpisode(i);
          },
        ),
      ),
    );
  }

  void _openSpeedSheet() {
    AppBottomSheet.show(
      context,
      title: loc.pcSpeed,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: pp.playbackSpeeds
            .map(
              (speed) => FluentChip(
                label: '${speed}x',
                selected: speed == pp.state.speed,
                onTap: () {
                  pp.setSpeed(speed);
                  Navigator.pop(context);
                },
              ),
            )
            .toList(),
      ),
    );
  }

  Future<void> _openAudioFxSheet() async {
    String? error;
    var switching = false;
    try {
      await pp.refreshAudioTracks(dp);
    } catch (_) {
      error = loc.pcAudioTrackFailed;
    }
    if (!mounted) return;
    AppBottomSheet.show(
      context,
      title: loc.pcAudioFx,
      child: StatefulBuilder(
        builder: (sheetContext, setSheetState) => ListenableBuilder(
          listenable: Listenable.merge([pp, dp]),
          builder: (context, _) {
            final tracks = dp.state.audioTracks;
            final selected = dp.state.currentAudioTrack.backendId;
            final volume = (pp.controller.volume ?? pp.state.volume).clamp(
              0.0,
              1.0,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(loc.pcVolume, style: AppTypography.body),
                    ),
                    Text(
                      '${(volume * 100).round()}%',
                      style: AppTypography.caption,
                    ),
                  ],
                ),
                Slider(
                  value: volume,
                  activeColor: AppTokens.accent,
                  inactiveColor: AppTokens.stroke,
                  label: '${(volume * 100).round()}%',
                  semanticFormatterCallback: (value) =>
                      '${loc.pcVolume} ${(value * 100).round()}%',
                  onChanged: pp.updateVolume,
                ),
                if (tracks.length > 1) ...[
                  const SizedBox(height: 8),
                  Text(loc.pcAudioTracks, style: AppTypography.body),
                  const SizedBox(height: 12),
                  IgnorePointer(
                    ignoring: switching,
                    child: Column(
                      children: List.generate(tracks.length, (index) {
                        final track = tracks[index];
                        final name = track.name.trim();
                        final duplicateName =
                            tracks
                                .where((other) => other.name.trim() == name)
                                .length >
                            1;
                        final label = name.isEmpty
                            ? '${loc.pcAudioTracks} ${index + 1}'
                            : duplicateName
                            ? '$name (${index + 1})'
                            : name;
                        return AppSheetOption(
                          label: label,
                          description: [
                            if (track.language.isNotEmpty &&
                                track.language != 'und')
                              track.language,
                            if (track.channels.isNotEmpty)
                              '${track.channels} ch',
                            if (duplicateName && track.groupId.isNotEmpty)
                              track.groupId,
                          ].join(' · '),
                          selected:
                              selected != null && selected == track.backendId,
                          onTap: () async {
                            if (switching || selected == track.backendId)
                              return;
                            setSheetState(() {
                              switching = true;
                              error = null;
                            });
                            try {
                              await pp.setAudioTrack(track, dataProvider: dp);
                            } catch (_) {
                              if (sheetContext.mounted)
                                setSheetState(
                                  () => error = loc.pcAudioTrackFailed,
                                );
                            } finally {
                              if (sheetContext.mounted)
                                setSheetState(() => switching = false);
                            }
                          },
                        );
                      }),
                    ),
                  ),
                  if (switching) const LinearProgressIndicator(),
                ],
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: AppTypography.caption.copyWith(
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const AndroidAudioFxPanel(compact: true, dark: false),
              ],
            );
          },
        ),
      ),
    );
  }

  void _openFitSheet() {
    final labels = [loc.pcFitContain, loc.pcFitFill, loc.pcFitCover];
    AppBottomSheet.show(
      context,
      title: loc.pcFit,
      scrollable: false,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(labels.length, (t) {
          return FluentChip(
            label: labels[t],
            selected: pp.viewModeIndex == t,
            onTap: () {
              pp.viewModeIndex = (t - 1) % viewModes.length;
              pp.cycleViewMode();
              Navigator.pop(context);
            },
          );
        }),
      ),
    );
  }

  void _openSubtitlesSheet() {
    AppBottomSheet.show(
      context,
      title: loc.pcSubtitles,
      titleTrailing: IconButton(
        tooltip: loc.settingsSubtitles,
        icon: AppIcon(AppIcons.settings02, color: AppTokens.text),
        onPressed: () {
          AndroidRoutes.push(
            context,
            const SubtitleSettingPage(android: true, fromWatchPage: true),
          ).then((_) => _restoreChromeAfterSheet());
        },
      ),
      child: ListenableBuilder(
        listenable: subs,
        builder: (context, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSearchField(
                hint: loc.pcSubSearchHint,
                margin: EdgeInsets.zero,
                onSubmitted: (q) {
                  final query = q.trim();
                  if (query.isEmpty) return;
                  subs.manualSearch(
                    query,
                    dp.epLinks
                            .elementAtOrNull(dp.state.currentEpIndex)
                            ?.episodeNumber ??
                        0,
                  );
                },
              ),
              const SizedBox(height: 12),
              AppSheetOption(
                label: loc.subSelectorOff,
                selected: subs.selectedTrack == null,
                onTap: () {
                  subs.changeTrack(null);
                  pp.toggleSubs(action: false);
                  Navigator.pop(context);
                },
              ),
              if (subs.isLoading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: AppLoading(size: 32, color: AppTokens.text),
                  ),
                )
              else if (subs.availableTracks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      loc.subSelectorUnavailable,
                      style: AppTypography.bodySub,
                    ),
                  ),
                )
              else
                ...() {
                  final tracks = subs.availableTracks;
                  final labels = SubtitleLabels.buildLabels(
                    tracks,
                    episodeNumber: pp.isOffline
                        ? 0
                        : dp.epLinks
                                  .elementAtOrNull(dp.state.currentEpIndex)
                                  ?.episodeNumber ??
                              0,
                  );
                  return List.generate(tracks.length, (i) {
                    final track = tracks[i];
                    return AppSheetOption(
                      label: labels[i],
                      selected: subs.selectedTrack?.url == track.url,
                      onTap: () async {
                        await subs.changeTrack(
                          track,
                          headers: dp.state.currentStream.customHeaders,
                        );
                        if (!mounted ||
                            !context.mounted ||
                            subs.selectedTrack != track ||
                            subs.errorMessage != null)
                          return;
                        pp.toggleSubs(action: true);
                        Navigator.pop(context);
                      },
                    );
                  });
                }(),
            ],
          );
        },
      ),
    );
  }

  Widget _autoNextCard(int seconds) {
    final next = dp.state.currentEpIndex + 1;
    final title = dp.epLinks[next].episodeTitle;
    return Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: () => pp.changeEpisode(next),
            child: Text(
              [
                loc.pcNextIn(seconds),
                if (title != null && title.isNotEmpty) title,
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _overlayText,
            ),
          ),
        ),
        IconButton(
          tooltip: loc.pcCancel,
          onPressed: pp.cancelAutoNext,
          icon: const Icon(Icons.close_rounded, color: Colors.white),
        ),
      ],
    );
  }
}
