import 'dart:async';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:material_ui/material_ui.dart';

class Player extends StatelessWidget {
  late final VideoController controller;
  Player(VideoController controller) {
    this.controller = controller;
  }

  @override
  Widget build(BuildContext context) {
    return Center(child: controller.getWidget());
  }
}

abstract class VideoController {
  /// Play the paused media
  Future<void> play();

  /// Pause the currently playing media
  Future<void> pause();

  // initiate a source
  Future<void> initiateVideo(String url,
      {Map<String, String>? headers = null, bool offline = false});

  /// Retuns the Widget of the player
  Widget getWidget();

  /// Seek the media to a particular position
  Future<void> seekTo(Duration duration);

  /// Set the playback speeds.
  /// upto 2x for windows & 10x for android
  Future<void> setSpeed(double speed);

  /// Set volume of the media.
  /// Range: 0 to 1
  Future<void> setVolume(double volume);

  void dispose();

  /// Add a listener for videoplayer controller
  void addListener(VoidCallback cb);

  /// Detach the listener from the controller
  void removeListener(VoidCallback cb);

  /// Set the player view mode
  void setFit(BoxFit fit);

  /// manage PiP
  Future<void> setPip(bool value);

  /// Playing state of the VideoPlayer
  bool? get isPlaying;

  /// Buffering state of the VideoPlayer
  bool? get isBuffering;

  /// Position of the video in milliseconds
  int? get position;

  /// Total duration of the video in milliseconds
  int? get duration;

  /// End of the buffered range, in seconds, matching the seek bar.
  int? get buffered;

  /// Volume level, a value between 0 and 1
  double? get volume;

  /// Url of currently playing media
  String? get activeMediaUrl;

  /// Initialisation status of player
  bool? get isInitialized;

  // List<QualityStream> get qualities;

  /// Tracks exposed by the loaded backend, not guesses from language labels.
  Future<List<AudioStream>> getAudioTracks();

  AudioStream? get selectedAudioTrack;

  /// Completes only after the backend accepts the requested track.
  Future<void> setAudioTrack(AudioStream aud);

  Future<void> setQuality(QualityStream qs);

  /// Apply the Kuma Audio FX chain to the live playback pipeline
  void applyAudioFx(AudioFxSettings settings);
}
