import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/ui/models/bottomSheets/subtitleSelectorSheet.dart';
import 'package:kumaanime/ui/models/widgets/player/audioFxPanel.dart';
import 'package:kumaanime/ui/models/bottomSheets/customControlsSheet.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class BottomControls extends StatelessWidget {
  const BottomControls({super.key});

  void showSheet(BuildContext context, Widget child) => showModalBottomSheet(
    isScrollControlled: true,
    backgroundColor: AppTokens.sheet,
    context: context,
    builder: (BuildContext context) {
      return child;
    },
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final dataProvider = context.read<PlayerDataProvider>();
    final playerProvider = context.read<PlayerProvider>();
    final loc = AppLocalizations.of(context);

    return dataProvider.state.controlsLocked
        ? Container()
        : Container(
            height: 40,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () {
                        showModalBottomSheet(
                          isScrollControlled: true,
                          context: context,
                          backgroundColor: palette.sheet,
                          showDragHandle: false,
                          barrierColor: Color.fromARGB(17, 255, 255, 255),
                          builder: (BuildContext context) {
                            return Container(
                              width: 400,
                              padding: EdgeInsets.all(20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Text(
                                      loc.bcChooseQuality,
                                      style: TextStyle(
                                        color: palette.text,
                                        fontSize: 20,
                                      ),
                                    ),
                                  ),
                                  ListView.builder(
                                    itemCount:
                                        dataProvider.state.qualities.length,
                                    shrinkWrap: true,
                                    physics: NeverScrollableScrollPhysics(),
                                    itemBuilder: (BuildContext context, index) {
                                      return Container(
                                        padding: EdgeInsets.only(
                                          left: 25,
                                          right: 25,
                                        ),
                                        child: ElevatedButton(
                                          onPressed: () async {
                                            Navigator.pop(context);
                                            try {
                                              final quality = dataProvider
                                                  .state
                                                  .qualities[index];
                                              await playerProvider.setQuality(
                                                quality,
                                                dataProvider: dataProvider,
                                              );
                                            } catch (_) {
                                              AppNotification.error(
                                                loc.langStreamFailed,
                                              );
                                            }
                                          },
                                          style: ElevatedButton.styleFrom(
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              // side: BorderSide(color: Colors.white)
                                            ),
                                            backgroundColor:
                                                dataProvider
                                                        .state
                                                        .qualities[index]
                                                        .url ==
                                                    dataProvider
                                                        .state
                                                        .currentQuality
                                                        .url
                                                ? palette.accent
                                                : palette.layer,
                                          ),
                                          child: Text(
                                            "${dataProvider.state.qualities[index].quality}",
                                            style: TextStyle(
                                              color:
                                                  dataProvider
                                                          .state
                                                          .qualities[index]
                                                          .url ==
                                                      dataProvider
                                                          .state
                                                          .currentQuality
                                                          .url
                                                  ? Colors.black
                                                  : palette.accent,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                      tooltip: loc.bcQualities,
                      icon: Icon(
                        Icons.high_quality_rounded,
                        color: Colors.white,
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        showSheet(
                          context,
                          CustomControlsBottomSheet(
                            dataProvider: dataProvider,
                            playerProvider: playerProvider,
                          ),
                        );
                      },
                      tooltip: loc.bcServers,
                      icon: Icon(Icons.source_rounded, color: Colors.white),
                    ),
                    IconButton(
                      onPressed: () {
                        showModalBottomSheet(
                          isScrollControlled: true,
                          backgroundColor: palette.sheet,
                          context: context,
                          builder: (context) => Container(
                            padding: EdgeInsets.only(
                              left: 20,
                              right: 20,
                              top: 15,
                            ),
                            height: MediaQuery.of(context).size.height - 80,
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 20),
                                  child: Text(
                                    loc.bcSelectEpisode,
                                    style: textStyle().copyWith(fontSize: 23),
                                  ),
                                ),
                                Expanded(
                                  child: SingleChildScrollView(
                                    padding: EdgeInsets.only(
                                      left: 6,
                                      right: 6,
                                      bottom: 20,
                                    ),
                                    child: Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: List.generate(
                                        dataProvider.epLinks.length,
                                        (index) {
                                          final isCurrent =
                                              index ==
                                              dataProvider.state.currentEpIndex;
                                          return GestureDetector(
                                            onTap: () {
                                              Navigator.pop(context);
                                              if (isCurrent) return;
                                              playerProvider.changeEpisode(
                                                index,
                                              );
                                            },
                                            child: Container(
                                              width: 52,
                                              height: 52,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isCurrent
                                                    ? palette.accent
                                                    : palette.layer,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Text(
                                                '${dataProvider.epLinks[index].episodeNumber}',
                                                style: TextStyle(
                                                  color: isCurrent
                                                      ? palette.onAccent
                                                      : palette.text,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 16,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      tooltip: loc.bcEpisodeList,
                      icon: Icon(Icons.view_list_rounded, color: Colors.white),
                    ),
                  ],
                ),

                //right side
                Row(
                  children: [
                    IconButton(
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (context) {
                            return playBackSpeedDialog(
                              context,
                              playerProvider,
                              dataProvider,
                            );
                          },
                        );
                      },
                      tooltip: loc.bcPlaybackSpeed,
                      icon: Icon(Icons.speed_rounded, color: Colors.white),
                    ),
                    IconButton(
                      onPressed: () {
                        final subController = context
                            .read<SubtitleController>();
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (context) => SubtitleSelectorSheet(
                            controller: subController,
                            playerProvider: playerProvider,
                            headers:
                                dataProvider.state.currentStream.customHeaders,
                            episodeNumber: dataProvider
                                .epLinks[dataProvider.state.currentEpIndex]
                                .episodeNumber,
                            onSettingsChanged: () {
                              dataProvider.initSubsettings();
                            },
                          ),
                        );
                      },
                      tooltip: loc.bcSubtitles,
                      icon: Icon(
                        !playerProvider.state.showSubs
                            ? Icons.subtitles_outlined
                            : Icons.subtitles_rounded,
                        color: Colors.white,
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          backgroundColor: palette.sheet,
                          builder: (context) => Padding(
                            padding: EdgeInsets.only(
                              left: 20,
                              right: 20,
                              bottom:
                                  MediaQuery.of(context).padding.bottom + 16,
                            ),
                            child: const SingleChildScrollView(
                              child: AudioFxPanel(compact: true),
                            ),
                          ),
                        );
                      },
                      icon: Icon(Icons.graphic_eq_rounded),
                      tooltip: loc.audioFxToolTip,
                      color: Colors.white,
                    ),
                    IconButton(
                      onPressed: () {
                        playerProvider.cycleViewMode();
                      },
                      icon: Icon(playerProvider.state.currentViewMode.icon),
                      tooltip: playerProvider.state.currentViewMode.desc,
                      color: Colors.white,
                    ),
                  ],
                ),
              ],
            ),
          );
  }

  Widget playBackSpeedDialog(
    BuildContext context,
    PlayerProvider pp,
    PlayerDataProvider dp,
  ) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final playbackSpeeds = pp.playbackSpeeds;
    return Container(
      height: MediaQuery.of(context).size.height / 2,
      child: AlertDialog(
        backgroundColor: palette.sheet,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                loc.bcSpeed,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: StatefulBuilder(
                builder: (context, setState) => Container(
                  // height: 230,
                  width: 250,
                  child: RadioGroup<double>(
                    groupValue: pp.state.speed,
                    onChanged: (val) {
                      pp.setSpeed(val ?? 1);
                      setState(() {});
                    },
                    child: ListView.builder(
                      itemCount: playbackSpeeds.length,
                      itemBuilder: (context, index) {
                        return Container(
                          margin: EdgeInsets.only(bottom: 5),
                          clipBehavior: Clip.hardEdge,
                          decoration: BoxDecoration(
                            color: palette.layer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap: () {
                                pp.setSpeed(playbackSpeeds[index]);
                                setState(() {});
                              },
                              child: Row(
                                children: [
                                  Radio<double>(value: playbackSpeeds[index]),
                                  Text(playbackSpeeds[index].toString() + "x"),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            Container(
              margin: EdgeInsets.only(top: 5),
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(loc.bcClose, style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
