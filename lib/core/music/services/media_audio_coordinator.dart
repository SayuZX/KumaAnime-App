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
  _Action? _pauseVideo;
  _Action? Function()? _captureVideo;
  _Action? _restoreVideo;
  _Action? _restoreMusic;
  bool _interrupted = false;
  _Action? Function()? _captureResume;
  _Action? _resumeMusic;
  _Action? _watch;
  Future<void>? _pending;
  int _generation = 0;
  int _resumeGeneration = 0;

  MediaAudioOwner get activeOwner =>
      _interrupted ? MediaAudioOwner.interrupted : _owner;

  bool get musicBlocked => _interrupted || _owner == MediaAudioOwner.video;

  void registerMusicPauser(_Action? pauser) {
    if (pauser == null) {
      final current = _pauseMusic;
      if (current != null) unregisterMusicPauser(current);
      return;
    }
    cancelMusicResume();
    _pauseMusic = pauser;
  }

  void unregisterMusicPauser(_Action pauser) {
    if (_pauseMusic != pauser) return;
    _pauseMusic = null;
    _captureResume = null;
    cancelMusicResume();
    release(MediaAudioOwner.music);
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
    try {
      await _pending;
      if (_owner == MediaAudioOwner.video && _watch != null) {
        if (_watch == _pauseVideo) _restoreVideo = _captureVideo?.call();
        await _watch?.call();
      } else {
        _restoreMusic = _captureResume?.call();
        await _pauseMusic?.call();
        if (_owner == MediaAudioOwner.music) _owner = MediaAudioOwner.none;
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

  Future<void> _claim(MediaAudioOwner owner, _Action? pause, {_Action? watch}) {
    if (_interrupted) return Future.value();
    final generation = ++_generation;
    _owner = owner;
    _watch = watch;
    if (watch == null) cancelMusicResume();
    final resumeGeneration = _resumeGeneration;
    return _enqueue(() async {
      if (generation != _generation || pause == null) return;
      try {
        if (watch != null && resumeGeneration == _resumeGeneration) {
          _resumeMusic ??= _captureResume?.call();
        }
        await pause();
      } catch (_) {
        if (_generation == generation) release(owner);
      }
    });
  }

  Future<void> claimForMusic() => _claim(MediaAudioOwner.music, _pauseVideo);

  /// Non-playback interruptions (including Nova World) never schedule resume.
  Future<void> claimForVideo() => _claim(MediaAudioOwner.video, _pauseMusic);

  Future<bool> claimForPlayback(_Action watch) async {
    if (_interrupted || _pauseVideo != watch) return false;
    if (_watch != watch) {
      await _claim(MediaAudioOwner.video, _pauseMusic, watch: watch);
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
    _watch = null;
    cancelMusicResume();
  }
}
