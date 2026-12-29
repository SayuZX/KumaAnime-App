import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/systemBars.dart';
import 'package:kumaanime/core/commons/utils.dart';
import 'package:better_player/better_player.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

final _resolutionLabel = RegExp(r'(\d{3,4})p', caseSensitive: false);

int streamQualityRank(String label) {
  final match = _resolutionLabel.firstMatch(label);
  if (match != null) return int.parse(match.group(1)!);
  return label.toLowerCase().contains('multi') ? 10000 : 0;
}

List<DeviceOrientation> watchPreferredOrientations() {
  switch (currentUserSettings?.playerOrientation ?? 'auto') {
    case 'portrait':
      return const [DeviceOrientation.portraitUp];
    case 'landscape':
      return const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ];
    default:
      return const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ];
  }
}

/// Orientation is a preference, not permission to hide the app chrome.
void applyWatchViewportMode({required bool fullscreen}) {
  SystemChrome.setPreferredOrientations(fullscreen
      ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
      : watchPreferredOrientations());
  SystemChrome.setEnabledSystemUIMode(
      fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  fullscreen ? hideSystemBars() : showSystemBars();
}

void restoreAppViewport() {
  SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  showSystemBars();
}

Future<BetterPlayerDataSource> dataSourceConfig(
  String url, {
  Map<String, String>? headers = null,
}) async {
  return BetterPlayerDataSource(
    BetterPlayerDataSourceType.network,
    url,
    videoFormat: await _getFormat(url, headers),
    // Media3 selects the actual audio tracks. The fork's parser may otherwise
    // overwrite a user's selection after initialization has completed.
    useAsmsAudioTracks: false,
    useAsmsTracks: true,
    bufferingConfiguration: BetterPlayerBufferingConfiguration(
      maxBufferMs: (currentUserSettings?.bufferSizeMs ?? 120000).clamp(
        30000,
        300000,
      ),
    ),
    cacheConfiguration: BetterPlayerCacheConfiguration(useCache: false),
    headers: headers,
    placeholder: PlayerLoadingWidget(),
  );
}

Future<BetterPlayerVideoFormat> _getFormat(
  String url,
  Map<String, String>? headers,
) async {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  if (path.endsWith('.m3u8') || path.endsWith('.m3u'))
    return BetterPlayerVideoFormat.hls;
  if (path.endsWith('.mpd') || path.endsWith('.dash'))
    return BetterPlayerVideoFormat.dash;
  if (path.endsWith('.mp4') || path.endsWith('.mkv') || path.endsWith('.webm'))
    return BetterPlayerVideoFormat.other;
  final mime = (await getMediaMimeType(url, headers))?.toLowerCase() ?? '';
  if (mime.contains('mpegurl') || mime.contains('mp2t'))
    return BetterPlayerVideoFormat.hls;
  if (mime.contains('dash')) return BetterPlayerVideoFormat.dash;
  return BetterPlayerVideoFormat.other;
}

class PlayerLoadingWidget extends StatelessWidget {
  const PlayerLoadingWidget({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const NovaMark(size: 48),
          const SizedBox(height: AppSpacing.md),
          Text(
            AppLocalizations.of(context).langLoadingStream,
            style: context.appColors.typography.bodyStrong.copyWith(color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

/**Format seconds to hour:min:sec format */
String getFormattedTime(int timeInSeconds) {
  String formatTime(int val) {
    return val.toString().padLeft(2, '0');
  }

  int hours = timeInSeconds ~/ 3600;
  int minutes = (timeInSeconds % 3600) ~/ 60;
  int seconds = timeInSeconds % 60;

  String formattedHours = hours == 0 ? '' : formatTime(hours);
  String formattedMins = formatTime(minutes);
  String formattedSeconds = formatTime(seconds);

  return "${formattedHours.length > 0 ? "$formattedHours:" : ''}$formattedMins:$formattedSeconds";
}
