import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/features/player/models/player_state.dart';

/// Coordinates buffering stall detection, exponential backoff retry, and
/// automatic server fallback without leaking timers across episode switches.
class PlaybackRecoveryService {
  PlaybackRecoveryService({
    this.maxRetries = 3,
    this.stallTimeout = const Duration(seconds: 22),
    this.baseBackoff = const Duration(milliseconds: 1200),
    this.onRetry,
    this.onFallbackServer,
  });

  final int maxRetries;
  final Duration stallTimeout;
  final Duration baseBackoff;
  final Future<void> Function(int attempt)? onRetry;
  final Future<bool> Function()? onFallbackServer;

  final ValueNotifier<NovaRecoveryState> state =
      ValueNotifier<NovaRecoveryState>(NovaRecoveryState.idle);

  Timer? _stallTimer;
  Timer? _retryTimer;
  bool _disposed = false;
  int _generation = 0;

  void reset() {
    if (_disposed) return;
    _generation++;
    _stallTimer?.cancel();
    _stallTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (state.value != NovaRecoveryState.idle) {
      state.value = NovaRecoveryState(maxAttempts: maxRetries);
    }
  }

  /// Starts or clears the buffering stall watchdog.
  void trackBuffering(bool isBuffering, {bool hasAlternativeServer = false}) {
    if (_disposed) return;
    if (!isBuffering) {
      _stallTimer?.cancel();
      _stallTimer = null;
      return;
    }
    if (_stallTimer != null || state.value.isRecovering || state.value.hasFatalError) return;
    final gen = _generation;
    _stallTimer = Timer(stallTimeout, () {
      if (_disposed || gen != _generation) return;
      _stallTimer = null;
      handleFailure('Playback stalled while buffering.', hasAlternativeServer: hasAlternativeServer);
    });
  }

  /// Handles a playback error or stall with bounded retries and automatic
  /// server fallback when retries are exhausted.
  Future<void> handleFailure(
    String reason, {
    bool hasAlternativeServer = false,
  }) async {
    if (_disposed) return;
    _stallTimer?.cancel();
    _stallTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;

    final nextAttempt = state.value.attempt + 1;
    final gen = ++_generation;

    if (nextAttempt <= maxRetries && onRetry != null) {
      state.value = NovaRecoveryState(
        attempt: nextAttempt,
        maxAttempts: maxRetries,
        isRecovering: true,
        hasFatalError: false,
        message: 'Reconnecting ($nextAttempt/$maxRetries)…',
        canFallbackServer: hasAlternativeServer,
      );
      final delay = Duration(
        milliseconds: baseBackoff.inMilliseconds * (1 << (nextAttempt - 1)),
      );
      _retryTimer = Timer(delay, () async {
        if (_disposed || gen != _generation) return;
        _retryTimer = null;
        try {
          await onRetry!(nextAttempt);
          if (!_disposed && gen == _generation) {
            state.value = state.value.copyWith(isRecovering: false);
          }
        } catch (error) {
          if (!_disposed && gen == _generation) {
            await handleFailure(error.toString(), hasAlternativeServer: hasAlternativeServer);
          }
        }
      });
      return;
    }

    if (hasAlternativeServer && onFallbackServer != null) {
      state.value = NovaRecoveryState(
        attempt: nextAttempt,
        maxAttempts: maxRetries,
        isRecovering: true,
        hasFatalError: false,
        message: 'Switching to backup server…',
        canFallbackServer: true,
      );
      bool switched;
      try {
        switched = await onFallbackServer!();
      } catch (error) {
        reason = error.toString();
        switched = false;
      }
      if (_disposed || gen != _generation) return;
      if (switched) {
        reset();
        return;
      }
    }

    state.value = NovaRecoveryState(
      attempt: nextAttempt,
      maxAttempts: maxRetries,
      isRecovering: false,
      hasFatalError: true,
      message: reason.isEmpty ? 'Unable to play this stream.' : reason,
      canFallbackServer: hasAlternativeServer,
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _stallTimer?.cancel();
    _retryTimer?.cancel();
    state.dispose();
  }
}
