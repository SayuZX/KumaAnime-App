import 'package:flutter/foundation.dart';

/// High-frequency timeline state isolated in its own [ValueNotifier] so
/// seekbar scrubbing and 60fps progress ticks never rebuild the controls chrome.
@immutable
class NovaTimelineState {
  const NovaTimelineState({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.isScrubbing = false,
    this.scrubPosition,
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final bool isScrubbing;
  final Duration? scrubPosition;

  Duration get displayPosition =>
      isScrubbing && scrubPosition != null ? scrubPosition! : position;

  double get progress {
    final total = duration.inMilliseconds;
    if (total <= 0) return 0.0;
    return (displayPosition.inMilliseconds / total).clamp(0.0, 1.0);
  }

  double get bufferedProgress {
    final total = duration.inMilliseconds;
    if (total <= 0) return 0.0;
    return (buffered.inMilliseconds / total).clamp(0.0, 1.0);
  }

  NovaTimelineState copyWith({
    Duration? position,
    Duration? duration,
    Duration? buffered,
    bool? isScrubbing,
    Duration? scrubPosition,
    bool clearScrub = false,
  }) {
    return NovaTimelineState(
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      isScrubbing: isScrubbing ?? this.isScrubbing,
      scrubPosition:
          clearScrub ? null : (scrubPosition ?? this.scrubPosition),
    );
  }
}

enum NovaGestureHudKind { none, brightness, volume, speed }

/// Live HUD state for vertical brightness/volume drags and speed-hold.
@immutable
class NovaGestureHudState {
  const NovaGestureHudState({
    this.kind = NovaGestureHudKind.none,
    this.value = 0.0,
    this.label = '',
  });

  static const empty = NovaGestureHudState();

  final NovaGestureHudKind kind;
  final double value;
  final String label;

  bool get visible => kind != NovaGestureHudKind.none;
}

/// Cumulative double-tap seek indicator (`-10s`, `+20s`, etc.).
@immutable
class NovaSeekFeedbackState {
  const NovaSeekFeedbackState({
    this.visible = false,
    this.isForward = true,
    this.totalSeconds = 0,
    this.revision = 0,
  });

  static const hidden = NovaSeekFeedbackState();

  final bool visible;
  final bool isForward;
  final int totalSeconds;
  final int revision;
}

/// Playback recovery & automatic fallback state.
@immutable
class NovaRecoveryState {
  const NovaRecoveryState({
    this.attempt = 0,
    this.maxAttempts = 3,
    this.isRecovering = false,
    this.hasFatalError = false,
    this.message = '',
    this.canFallbackServer = false,
  });

  static const idle = NovaRecoveryState();

  final int attempt;
  final int maxAttempts;
  final bool isRecovering;
  final bool hasFatalError;
  final String message;
  final bool canFallbackServer;

  NovaRecoveryState copyWith({
    int? attempt,
    int? maxAttempts,
    bool? isRecovering,
    bool? hasFatalError,
    String? message,
    bool? canFallbackServer,
  }) {
    return NovaRecoveryState(
      attempt: attempt ?? this.attempt,
      maxAttempts: maxAttempts ?? this.maxAttempts,
      isRecovering: isRecovering ?? this.isRecovering,
      hasFatalError: hasFatalError ?? this.hasFatalError,
      message: message ?? this.message,
      canFallbackServer: canFallbackServer ?? this.canFallbackServer,
    );
  }
}

/// Next-episode auto-play countdown card state.
@immutable
class NovaNextEpisodeState {
  const NovaNextEpisodeState({
    this.visible = false,
    this.nextTitle = '',
    this.episodeLabel = '',
    this.remainingSeconds = 0,
    this.totalSeconds = 8,
  });

  static const hidden = NovaNextEpisodeState();

  final bool visible;
  final String nextTitle;
  final String episodeLabel;
  final int remainingSeconds;
  final int totalSeconds;

  double get progress => totalSeconds <= 0
      ? 0.0
      : (1.0 - (remainingSeconds / totalSeconds)).clamp(0.0, 1.0);
}
