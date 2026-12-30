import 'dart:async';

enum MediaAudioOwner { none, music, video, interrupted }

typedef _Action = Future<void> Function();

/// Serializes engine handoffs. Ownership changes synchronously so a pending
/// start can see that a newer request superseded it before it emits audio.
class MediaAudioCoordinator {
  MediaAudioCoordinator._();

  static final MediaAudioCoordinator instance = MediaAudioCoordinator._();

  MediaAudioOwner _owner = MediaAudioOwner.none;
  _Action? _pauseMusic;
  _Action? _retireMusic;
  _Action? _pauseVideo;
  _Action? Function()? _captureVideo;
  _Action? _restoreVideo;
  _Action? _restoreMusic;
  bool _interrupted = false;
  _Action? Function()? _captureResume;
  _Action? _resumeMusic;
  _Action? _watch;
  _Action? _activeWatch;
  bool _videoSilent = false;
  Future<void>? _pending;
  int _generation = 0;
  int _resumeGeneration = 0;

  MediaAudioOwner get activeOwner =>
      _interrupted ? MediaAudioOwner.interrupted : _owner;

  bool get musicBlocked => _interrupted || _owner == MediaAudioOwner.video;

  bool isMusicClient(_Action pauser) => _pauseMusic == pauser;

  void registerMusicPauser(_Action? pauser, {_Action? onReplace}) {
    if (pauser == null) {
      final current = _pauseMusic;
      if (current != null) unregisterMusicPauser(current);
      return;
    }
    final previous = _pauseMusic;
    if (previous == pauser) return;
    final retire =
        _retireMusic ?? (_owner == MediaAudioOwner.music ? previous : null);
    cancelMusicResume();
    _pauseMusic = pauser;
    _retireMusic = onReplace;
    if (retire != null) {
      release(MediaAudioOwner.music);
      unawaited(_enqueue(retire));
    }
  }

  void unregisterMusicPauser(_Action pauser, {Future<void>? closing}) {
    if (_pauseMusic != pauser) return;
    _pauseMusic = _retireMusic = null;
    _captureResume = null;
    cancelMusicResume();
    release(MediaAudioOwner.music);
    if (closing != null) unawaited(_enqueue(() => closing));
  }

  /// Capture the interrupted track, not whichever track is selected at exit.
  void registerMusicResume(_Action? Function()? capture) {
    cancelMusicResume();
    _captureResume = capture;
  }

  void cancelMusicResume() {
    ++_resumeGeneration;
    _resumeMusic = _restoreMusic = null;
  }

  void registerVideoPauser(_Action? pauser, {_Action? Function()? capture}) {
    if (_pauseVideo != pauser) _videoSilent = false;
    _pauseVideo = pauser;
    _captureVideo = capture;
    _restoreVideo = null;
  }

  void unregisterVideoPauser(_Action pauser) {
    if (_pauseVideo == pauser) registerVideoPauser(null);
  }

  /// Block new transport claims before awaiting any native pause. A Watch
  /// session keeps its original deferred track until Watch itself ends.
  Future<bool> interruptPlayback() async {
    if (_interrupted) return false;
    _interrupted = true;
    final resumeGeneration = _resumeGeneration;
    try {
      final pending = _pending;
      if (pending != null) await pending;
      if (_owner == MediaAudioOwner.video && _watch != null) {
        if (_watch == _pauseVideo) _restoreVideo = _captureVideo?.call();
        await _watch?.call();
      } else if (_restoreMusic == null) {
        if (resumeGeneration == _resumeGeneration) {
          _restoreMusic = _captureResume?.call();
        }
        await _pauseMusic?.call();
        if (_owner == MediaAudioOwner.music) _owner = MediaAudioOwner.none;
        _videoSilent = true;
      }
      return true;
    } catch (_) {
      _restoreVideo = _restoreMusic = null;
      _interrupted = false;
      return false;
    }
  }

  Future<void> restorePlayback({required bool resume}) async {
    if (!_interrupted) return;
    final restore = _owner == MediaAudioOwner.video
        ? _restoreVideo
        : _restoreMusic;
    _restoreVideo = _restoreMusic = null;
    _interrupted = false;
    if (!resume) {
      cancelMusicResume();
      return;
    }
    await restore?.call();
  }

  Future<void> _enqueue(_Action action) {
    final previous = _pending;
    final next = previous == null
        ? Future<void>.microtask(action)
        : previous.then((_) => action());
    _pending = next;
    return next.whenComplete(() {
      if (identical(_pending, next)) _pending = null;
    });
  }

  Future<void> _claim(MediaAudioOwner owner, {_Action? watch}) {
    if (_interrupted) return Future.value();
    final generation = ++_generation;
    _owner = owner;
    _watch = watch;
    if (owner == MediaAudioOwner.video) _videoSilent = false;
    if (watch == null) cancelMusicResume();
    final resumeGeneration = _resumeGeneration;
    return _enqueue(() async {
      if (generation != _generation) return;
      // Resolve the previous engine only when this handoff actually runs. A
      // superseded claim may never have paused the still-audible transport.
      final fromWatch = _activeWatch != null;
      final pause =
          _activeWatch ??
          (owner == MediaAudioOwner.video
              ? _pauseMusic
              : _videoSilent
              ? null
              : _pauseVideo);
      try {
        if (watch != null &&
            !fromWatch &&
            resumeGeneration == _resumeGeneration) {
          _resumeMusic ??= _captureResume?.call();
        }
        if (pause != watch) await pause?.call();
        // A different Watch may have won while the old engine was pausing.
        // It inherits the completed handoff, not another pause of that engine.
        if (fromWatch || owner == MediaAudioOwner.video) _activeWatch = _watch;
      } catch (_) {
        if (_generation == generation) release(owner);
      }
    });
  }

  Future<void> claimForMusic() => _claim(MediaAudioOwner.music);

  /// A video client without a Watch callback never schedules music resume.
  Future<void> claimForVideo() => _claim(MediaAudioOwner.video);

  Future<bool> claimForPlayback(_Action watch) async {
    if (_interrupted || _pauseVideo != watch) return false;
    if (_watch != watch) {
      await _claim(MediaAudioOwner.video, watch: watch);
    } else {
      await _pending;
    }
    return !_interrupted && _watch == watch && _pauseVideo == watch;
  }

  /// Only a terminal playback event or leaving Watch returns focus. Never
  /// await the resume callback inside the queue: it may itself claim music.
  Future<void> finishPlayback(_Action watch) async {
    if (_watch != watch) return;
    final generation = _generation;
    await _pending;
    if (_generation != generation || _watch != watch) return;
    final resume = _resumeMusic;
    _videoSilent = true;
    release(MediaAudioOwner.video);
    if (_interrupted) {
      _restoreVideo = null;
      _restoreMusic = resume;
    } else {
      await resume?.call();
    }
  }

  void release(MediaAudioOwner owner) {
    if (_owner != owner) return;
    if (_interrupted && owner == MediaAudioOwner.music) {
      _owner = MediaAudioOwner.none;
      return;
    }
    ++_generation;
    _owner = MediaAudioOwner.none;
    _watch = _activeWatch = null;
    cancelMusicResume();
  }
}
