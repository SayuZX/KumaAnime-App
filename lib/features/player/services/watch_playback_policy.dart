import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/database/aniskip/aniskip.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';

/// Prefer the same server even when its quality choices changed between episodes.
VideoStream preferredEpisodeStream(List<VideoStream> streams, VideoStream prior) {
  String qualityOf(VideoStream stream) {
    final label = stream.quality;
    final suffix = label.indexOf('[');
    return (suffix < 0 ? label : label.substring(0, suffix)).trim();
  }

  final server = prior.resolvedServerId;
  final quality = qualityOf(prior);
  VideoStream? sameServer;
  for (final stream in streams) {
    if (stream.resolvedServerId != server) continue;
    if (qualityOf(stream) == quality) return stream;
    sameServer ??= stream;
  }
  return sameServer ?? streams.first;
}

bool canAutoPlayNext(PlayerDataProvider data, PlayerProvider player) =>
    !player.isOffline &&
    !player.autoNextCancelled &&
    (currentUserSettings?.autoPlayNext ?? true) &&
    data.state.currentEpIndex + 1 < data.epLinks.length;

int? autoNextCountdownSeconds(
  PlayerDataProvider data,
  PlayerProvider player,
  int durationMs,
  int positionMs,
) {
  final remaining = durationMs - positionMs;
  final countdown = currentUserSettings?.autoPlayCountdown ?? 10;
  if (durationMs <= 0 || remaining <= 0 || remaining > countdown * 1000 ||
      !canAutoPlayNext(data, player)) {
    return null;
  }
  return (remaining + 999) ~/ 1000;
}

/// Opening end is inclusive; ending end is exclusive. Never jump to completion.
int? autoSkipSeconds({
  required int positionSeconds,
  required int durationMs,
  required SkipInterval? opening,
  required SkipInterval? ending,
}) {
  final int target;
  if (opening != null && positionSeconds >= opening.start && positionSeconds <= opening.end) {
    target = opening.end + 1;
  } else if (ending != null && positionSeconds >= ending.start && positionSeconds < ending.end) {
    target = ending.end;
  } else {
    return null;
  }
  return target * 1000 < durationMs ? target - positionSeconds : null;
}
