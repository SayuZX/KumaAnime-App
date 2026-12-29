import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/player/mobileControls/bottomControls.dart';
import 'package:kumaanime/ui/models/widgets/player/mobileControls/topControls.dart';
import 'package:kumaanime/ui/models/widgets/player/squigglySlider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/features/player/controls/player_chrome_frame.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class MobileControls extends StatefulWidget {
  const MobileControls({super.key});

  @override
  State<MobileControls> createState() => _MobileControlsState();
}

class _MobileControlsState extends State<MobileControls> {
  int get skipDuration => currentUserSettings?.skipDuration ?? 10;
  int get megaSkipDuration => currentUserSettings?.megaSkipDuration ?? 85;

  @override
  void dispose() {
    _fn.dispose();
    super.dispose();
  }

  final _fn = FocusNode();

  void _keyListenerEvent(KeyEvent event) {
    if (event is KeyUpEvent) return;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.mediaPlayPause:
        provider.togglePlayback();
        break;
      case LogicalKeyboardKey.mediaPause:
        provider.controller.pause();
        break;
      case LogicalKeyboardKey.mediaPlay:
        provider.play();
        break;
      case LogicalKeyboardKey.mediaTrackNext:
        if (dataProvider.state.currentEpIndex + 1 ==
            dataProvider.epLinks.length)
          return;
        provider.playPreloadedEpisode(dataProvider);
        break;
      case LogicalKeyboardKey.mediaTrackPrevious:
        if (dataProvider.state.currentEpIndex == 0) return;
        provider.changeEpisode(dataProvider.state.currentEpIndex - 1);
        break;
      case LogicalKeyboardKey.mediaFastForward:
        provider.fastForward(skipDuration);
        break;
      case LogicalKeyboardKey.mediaRewind:
        provider.fastForward(-skipDuration);
        break;
      case LogicalKeyboardKey.select:
        {
          if (!provider.state.controlsVisible) {
            provider.toggleControlsVisibility();
          }
          break;
        }
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.arrowDown:
      case LogicalKeyboardKey.arrowLeft:
      case LogicalKeyboardKey.arrowRight:
        {
          if (!provider.state.controlsVisible) {
            provider.toggleControlsVisibility();
          }
        }

      default:
        break;
    }
  }

  late PlayerProvider provider;
  late PlayerDataProvider dataProvider;

  @override
  Widget build(BuildContext context) {
    dataProvider = context.watch<PlayerDataProvider>();
    provider = context.watch<PlayerProvider>();
    final loc = AppLocalizations.of(context);
    return KeyboardListener(
      focusNode: _fn,
      autofocus: true,
      onKeyEvent: _keyListenerEvent,
      child: PlayerChromeFrame(
        top: (_) => TopControls(provider: provider, dataProvider: dataProvider),
        center: (_) => dataProvider.state.controlsLocked
            ? const SizedBox.shrink()
            : centerControls(context),
        bottom: (layout) => dataProvider.state.controlsLocked
            ? const SizedBox.shrink()
            : Column(children: [
                SizedBox(height: 48, child: Row(children: [
                  if (layout.width > 240)
                    SizedBox(width: layout.compact ? 54 : 120, child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(layout.compact ? dataProvider.state.currentTimeStamp
                          : '${dataProvider.state.currentTimeStamp} / ${dataProvider.state.maxTimeStamp}',
                          style: const TextStyle(color: Colors.white)),
                    )),
                  Expanded(child: SizedBox(height: 48, child: StyledSeekBar(
                    style: seekbarStyleFromString(currentUserSettings?.seekbarStyle),
                    value: dataProvider.state.sliderValue.toDouble(),
                    max: (provider.controller.duration ?? 0) / 1000,
                    secondaryValue: provider.controller.buffered?.toDouble(),
                    isPlaying: provider.state.playerState == PlayerState.playing,
                    activeColor: context.appColors.accent,
                    onChanged: (value) => dataProvider.update(dataProvider.state.copyWith(sliderValue: value.round())),
                    onChangeEnd: (value) => provider.seekTo(Duration(milliseconds: (value * 1000).round())),
                  ))),
                  if (layout.width > 360 && (currentUserSettings?.enableMegaSkip ?? true))
                    SizedBox(width: 116, child: FittedBox(fit: BoxFit.scaleDown, child: megaSkipButton(loc))),
                  if (layout.compact) _fullscreenButton(),
                ])),
                if (!layout.compact)
                  Expanded(child: Row(children: [
                    const Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: BottomControls())),
                    _fullscreenButton(),
                  ])),
              ]),
      ),
    );
  }

  Widget _fullscreenButton() {
    return IconButton(
      tooltip: provider.fullscreen ? 'Exit fullscreen' : 'Fullscreen',
      onPressed: () => provider.setFullscreen(!provider.fullscreen),
      icon: Icon(provider.fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
        color: Colors.white, size: 26),
    );
  }

  ElevatedButton megaSkipButton(AppLocalizations loc) {
    int posInSec = ((provider.controller.position ?? 0) / 1000).toInt();
    final isAtOp =
        dataProvider.state.opSkip != null &&
        posInSec >= dataProvider.state.opSkip!.start &&
        posInSec <= dataProvider.state.opSkip!.end;
    final isAtEd =
        dataProvider.state.edSkip != null &&
        posInSec >= dataProvider.state.edSkip!.start &&
        posInSec <= dataProvider.state.edSkip!.end;

    return ElevatedButton(
      onPressed: () {
        provider.fastForward(
          isAtOp
              ? dataProvider.state.opSkip!.end - posInSec
              : isAtEd
              ? dataProvider.state.edSkip!.end - posInSec
              : megaSkipDuration,
        );
      },
      style: ElevatedButton.styleFrom(
        backgroundColor: Color.fromARGB(68, 0, 0, 0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
          side: BorderSide(color: AppTokens.accent),
        ),
      ),
      child: Container(
        height: 50,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: Text(
                isAtOp
                    ? loc.mcSkipOp
                    : isAtEd
                    ? loc.mcSkipEd
                      : loc.mcMegaSkipSeconds(megaSkipDuration),
                style: TextStyle(color: Colors.white, fontSize: 17),
              ),
            ),
            Icon(Icons.fast_forward_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }

  Widget centerControls(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final index = dataProvider.state.currentEpIndex;
    final episodes = dataProvider.epLinks.length > 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (episodes)
          IconButton(
            tooltip: index == 0 ? loc.mcAlreadyFirstEpisode : loc.tcEpisodeNumber(index),
            color: Colors.white,
            onPressed: () {
              if (index > 0) {
                provider.changeEpisode(index - 1);
              } else {
                AppNotification.info(loc.mcAlreadyFirstEpisode);
              }
            },
            icon: const Icon(Icons.skip_previous_rounded),
          ),
        IconButton(
          tooltip: '−$skipDuration s',
          color: Colors.white,
          onPressed: () => provider.fastForward(-skipDuration),
          icon: const Icon(Icons.fast_rewind_rounded),
        ),
        SizedBox.square(
          dimension: 56,
          child: Stack(alignment: Alignment.center, children: [
            if (provider.state.playerState == PlayerState.buffering)
              Positioned.fill(child: CircularProgressIndicator(color: AppTokens.accent)),
            IconButton(
              tooltip: provider.controller.isPlaying == true ? loc.dlPause : loc.pcPlayNow,
              onPressed: provider.togglePlayback,
              icon: Icon(provider.controller.isPlaying == true ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white, size: 34),
            ),
          ]),
        ),
        IconButton(
          tooltip: '+$skipDuration s',
          color: Colors.white,
          onPressed: () => provider.fastForward(skipDuration),
          icon: const Icon(Icons.fast_forward_rounded),
        ),
        if (episodes)
          IconButton(
            tooltip: index + 1 >= dataProvider.epLinks.length ? loc.mcAlreadyFinalEpisode : loc.tcEpisodeNumber(index + 2),
            color: Colors.white,
            onPressed: () {
              if (index + 1 < dataProvider.epLinks.length) {
                provider.changeEpisode(index + 1);
              } else {
                AppNotification.info(loc.mcAlreadyFinalEpisode);
              }
            },
            icon: const Icon(Icons.skip_next_rounded),
          ),
      ],
    );
  }
}
