import 'package:material_ui/material_ui.dart';

/// Lifecycle states of the Nova playback engine.
enum NovaPlaybackStatus {
  idle,
  loading,
  ready,
  playing,
  paused,
  buffering,
  recovering,
  completed,
  error,
}

/// Video scaling mode inside the viewport.
enum NovaVideoFit {
  contain(BoxFit.contain, 'Fit'),
  cover(BoxFit.cover, 'Zoom'),
  fill(BoxFit.fill, 'Stretch');

  const NovaVideoFit(this.boxFit, this.label);

  final BoxFit boxFit;
  final String label;

  NovaVideoFit next() =>
      NovaVideoFit.values[(index + 1) % NovaVideoFit.values.length];
}

/// Skip prompt category (intro, outro, or configurable mega-skip).
enum NovaSkipKind { intro, outro, mega }

/// Media source descriptor passed to any [NovaPlaybackEngine].
@immutable
class NovaMediaSource {
  const NovaMediaSource({
    required this.url,
    this.headers = const {},
    this.offline = false,
    this.title = '',
    this.subtitle = '',
    this.episodeIndex = 0,
    this.episodeNumber,
    this.totalEpisodes = 1,
    this.qualityLabel = 'Auto',
    this.serverLabel = '',
  });

  final String url;
  final Map<String, String> headers;
  final bool offline;
  final String title;
  final String subtitle;
  final int episodeIndex;
  final int? episodeNumber;
  final int totalEpisodes;
  final String qualityLabel;
  final String serverLabel;

  NovaMediaSource copyWith({
    String? url,
    Map<String, String>? headers,
    bool? offline,
    String? title,
    String? subtitle,
    int? episodeIndex,
    int? episodeNumber,
    int? totalEpisodes,
    String? qualityLabel,
    String? serverLabel,
  }) {
    return NovaMediaSource(
      url: url ?? this.url,
      headers: headers ?? this.headers,
      offline: offline ?? this.offline,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      episodeIndex: episodeIndex ?? this.episodeIndex,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      totalEpisodes: totalEpisodes ?? this.totalEpisodes,
      qualityLabel: qualityLabel ?? this.qualityLabel,
      serverLabel: serverLabel ?? this.serverLabel,
    );
  }
}

@immutable
class NovaQualityOption {
  const NovaQualityOption({
    required this.id,
    required this.label,
    this.width,
    this.height,
    this.bitrate,
    this.url,
    this.isAuto = false,
    this.isSelected = false,
  });

  final String id;
  final String label;
  final int? width;
  final int? height;
  final int? bitrate;
  final String? url;
  final bool isAuto;
  final bool isSelected;
}

@immutable
class NovaServerOption {
  const NovaServerOption({
    required this.id,
    required this.name,
    this.provider = '',
    this.quality = '',
    this.isDub = false,
    this.isSelected = false,
  });

  final String id;
  final String name;
  final String provider;
  final String quality;
  final bool isDub;
  final bool isSelected;
}

@immutable
class NovaEpisodeItem {
  const NovaEpisodeItem({
    required this.index,
    required this.number,
    required this.title,
    this.thumbnailUrl = '',
    this.progress = 0.0,
    this.isCurrent = false,
    this.isWatched = false,
  });

  final int index;
  final int number;
  final String title;
  final String thumbnailUrl;
  final double progress;
  final bool isCurrent;
  final bool isWatched;
}

@immutable
class NovaSubtitleTrack {
  const NovaSubtitleTrack({
    required this.id,
    required this.label,
    this.language = '',
    this.sourceUrl,
    this.isOff = false,
    this.isSelected = false,
  });

  final String id;
  final String label;
  final String language;
  final String? sourceUrl;
  final bool isOff;
  final bool isSelected;
}

@immutable
class NovaSubtitleStyle {
  const NovaSubtitleStyle({
    this.fontSize = 18.0,
    this.bottomMargin = 28.0,
    this.backgroundOpacity = 0.55,
    this.hasOutline = true,
    this.timeOffsetMs = 0,
    this.enabled = true,
  });

  final double fontSize;
  final double bottomMargin;
  final double backgroundOpacity;
  final bool hasOutline;
  final int timeOffsetMs;
  final bool enabled;

  NovaSubtitleStyle copyWith({
    double? fontSize,
    double? bottomMargin,
    double? backgroundOpacity,
    bool? hasOutline,
    int? timeOffsetMs,
    bool? enabled,
  }) {
    return NovaSubtitleStyle(
      fontSize: fontSize ?? this.fontSize,
      bottomMargin: bottomMargin ?? this.bottomMargin,
      backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
      hasOutline: hasOutline ?? this.hasOutline,
      timeOffsetMs: timeOffsetMs ?? this.timeOffsetMs,
      enabled: enabled ?? this.enabled,
    );
  }
}

@immutable
class NovaSkipPrompt {
  const NovaSkipPrompt({
    required this.label,
    required this.targetPosition,
    required this.kind,
  });

  final String label;
  final Duration targetPosition;
  final NovaSkipKind kind;
}

/// Engine-emitted immutable playback snapshot.
@immutable
class NovaPlaybackSnapshot {
  const NovaPlaybackSnapshot({
    this.status = NovaPlaybackStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.speed = 1.0,
    this.volume = 1.0,
    this.fit = NovaVideoFit.contain,
    this.isInitialized = false,
    this.isPip = false,
    this.errorMessage,
  });

  final NovaPlaybackStatus status;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double speed;
  final double volume;
  final NovaVideoFit fit;
  final bool isInitialized;
  final bool isPip;
  final String? errorMessage;

  bool get isPlaying => status == NovaPlaybackStatus.playing;
  bool get isBuffering =>
      status == NovaPlaybackStatus.buffering ||
      status == NovaPlaybackStatus.loading ||
      status == NovaPlaybackStatus.recovering;
  bool get hasError => status == NovaPlaybackStatus.error;

  NovaPlaybackSnapshot copyWith({
    NovaPlaybackStatus? status,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? speed,
    double? volume,
    NovaVideoFit? fit,
    bool? isInitialized,
    bool? isPip,
    String? errorMessage,
    bool clearError = false,
  }) {
    return NovaPlaybackSnapshot(
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      speed: speed ?? this.speed,
      volume: volume ?? this.volume,
      fit: fit ?? this.fit,
      isInitialized: isInitialized ?? this.isInitialized,
      isPip: isPip ?? this.isPip,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Formats durations into compact cinematic timecodes (`04:12` or `1:04:12`).
String formatNovaTimecode(Duration d) {
  final totalSeconds = d.inSeconds < 0 ? 0 : d.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mm:$ss';
  return '$mm:$ss';
}
