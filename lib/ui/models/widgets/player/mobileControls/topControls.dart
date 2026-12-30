import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nova_together/presentation/watch_together/watch_launch.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/pages/settingPages/playback.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class TopControls extends StatelessWidget {
  const TopControls({
    super.key,
    required this.provider,
    required this.dataProvider,
  });

  final PlayerProvider provider;
  final PlayerDataProvider dataProvider;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final epTitle = provider.isOffline
        ? loc.tcEpisodeNumber(dataProvider.state.currentEpIndex + 1)
        : dataProvider.epLinks.elementAtOrNull(dataProvider.state.currentEpIndex)?.episodeTitle;
    return Container(
        alignment: Alignment.topCenter,
        child: Container(
          height: 50,
          child: Row(
            children: [
              if (!dataProvider.state.controlsLocked)
                AppIconButton(
                  icon: AppIcons.arrowDown01,
                  tooltip: loc.imGoBack,
                  color: Colors.white,
                  onPressed: () {
                    if (provider.fullscreen) {
                      provider.setFullscreen(false);
                    } else {
                      Navigator.maybePop(context);
                    }
                  },
                ),
              Expanded(
                child: dataProvider.state.controlsLocked
                    ? Container()
                    : Text(
                        epTitle == null || epTitle.isEmpty ? dataProvider.showTitle : epTitle,
                        style: const TextStyle(color: Colors.white, fontSize: 17),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              if (!provider.isOffline && !dataProvider.state.controlsLocked)
                WatchLaunch(title: dataProvider.showTitle, pause: () async {
                  provider.cancelAutoNext();
                  provider.setFullscreen(false);
                  await provider.controller.pause();
                }),
              if (kDebugMode && !dataProvider.state.controlsLocked && MediaQuery.sizeOf(context).width >= 420 && provider.fullscreen)
                IconButton(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (BuildContext context) => AlertDialog(
                        backgroundColor: Colors.black,
                        contentTextStyle: TextStyle(color: Colors.white),
                        title: Text("VideoStream info", style: TextStyle(color: context.appColors.accent)),
                        content: Text(
                          "Resolution: ${dataProvider.state.currentQuality.resolution}"
                          "\nProvider: ${dataProvider.state.preferredServer}"
                          "\nServer: ${dataProvider.state.currentStream.server} ${dataProvider.state.currentStream.backup ? "\(backup\)" : ''}"
                          "\nQuality: ${dataProvider.state.currentQuality.quality}"
                          "\nBandwidth: ${dataProvider.state.currentQuality.bandwidth ?? 'N/A'}"
                          "\nSubtitle: ${dataProvider.state.currentStream.subtitle != null ? "${dataProvider.state.currentStream.subtitleFormat}" : "N/A"}",
                        ),
                      ),
                    );
                  },
                  icon: Icon(
                    Icons.info_rounded,
                    color: Colors.white,
                  ),
                ),
              if (!dataProvider.state.controlsLocked)
                IconButton(
                  onPressed: () {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (context) => PlaybackSetting(
                                  fromWatchPage: true,
                                ))).then((val) {
                      if (!context.mounted) return;
                      dataProvider.initSubsettings();
                    });
                  },
                  tooltip: loc.tcPlayerSettings,
                  icon: Icon(
                    Icons.video_settings_rounded,
                    color: Colors.white,
                  ),
                ),
              IconButton(
                onPressed: () {
                  dataProvider.toggleControlsLock();
                },
                icon: Icon(
                  !dataProvider.state.controlsLocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
    );
  }

}