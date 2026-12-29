import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/database/aniskip/aniskip.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/ui/models/sources.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';
import 'package:material_ui/material_ui.dart';

/// Handle the state of player. manages datas like quality, servers etc..
class PlayerDataProvider extends ChangeNotifier {
  PlayerDataProviderState _state;
  List<EpisodeDetails> epLinks;
  String showTitle; // Title of the anime
  String? coverImageUrl;
  int showId; // Id of the anime
  final String contentId;
  final int? totalEpisodes;
  final double? rating;
  String selectedSource;
  int startIndex; // Index of episode to start from
  List<AlternateDatabaseId> altDatabases;
  double? lastWatchDuration;
  bool preferDubs;
  ContentKind contentKind;

  PlayerDataProvider({
    required List<VideoStream> initialStreams,
    required VideoStream initialStream,
    required this.epLinks,
    required this.showTitle,
    required this.selectedSource,
    required this.showId,
    required this.startIndex,
    required this.altDatabases,
    required this.lastWatchDuration,
    String? contentId,
    this.totalEpisodes,
    this.rating,
    this.coverImageUrl,
    this.preferDubs = false,
    this.contentKind = ContentKind.unknown,
  }) : contentId = contentId?.trim().isNotEmpty == true
           ? contentId!.trim()
           : showId.toString(),
       _state = PlayerDataProviderState(
         streams: initialStreams,
         currentStream: initialStream,
         controlsLocked: false,
         qualities: [],
         currentQuality: QualityStream.paceholder(),
         audioTracks: [],
         currentAudioTrack: AudioStream.placeholder(),
         currentEpIndex: startIndex,
         preloadStarted: false,
         preloadedSources: [],
         currentTimeStamp: '00:00',
         maxTimeStamp: '00:00',
         preferredServer: selectedSource,
         sliderValue: 0,
       );
  String contentAccessDocId(int episodeIndex) {
    if (contentKind == ContentKind.anime &&
        RegExp(r'^\d+$').hasMatch(contentId)) {
      return '${contentId}_$episodeIndex';
    }
    final digest = sha256
        .convert(utf8.encode('${contentKind.name}:${contentId.trim()}'))
        .toString();
    return '${contentKind.name}_${digest}_$episodeIndex';
  }

  PlayerDataProviderState get state => _state;

  SubtitleSettings? _subtitleSettings;
  SubtitleSettings get subtitleSettings =>
      _subtitleSettings ?? SubtitleSettings();

  bool _disposed = false;
  int _sourceGeneration = 0;
  int _settingsGeneration = 0;
  Future<List<VideoStream>>? _preload;
  String? preferredQuality;

  @override
  void dispose() {
    _disposed = true;
    _sourceGeneration++;
    _settingsGeneration++;
    _preload = null;
    super.dispose();
  }

  Future<void> initSubsettings() async {
    final generation = ++_settingsGeneration;
    final preferences = await UserPreferences.getUserPreferences();
    if (generation != _settingsGeneration) return;
    _subtitleSettings = preferences.subtitleSettings ?? SubtitleSettings();
    _state = _state.copyWith(subsInited: true);
    notifyListeners();
  }

  /// Renditions of the last parsed master playlist, used to resolve which audio
  /// rendition belongs to a selected variant.
  ParsedHlsMaster? _parsedMaster;

  /// The audio rendition a given variant needs, or null when the variant already
  /// carries its own audio (muxed) and nothing has to be attached.
  AudioStream? externalAudioFor(QualityStream? quality) {
    final master = _parsedMaster;
    if (master == null || !master.hasSeparateAudio) return null;
    final candidates = master.audioStreams
        .where(
          (track) =>
              quality?.audioGroup == null ||
              track.groupId == quality!.audioGroup,
        )
        .toList();
    if (candidates.isEmpty) return null;
    final current = _state.currentAudioTrack;
    final matches = candidates
        .where(
          (track) =>
              track.url == current.url && track.groupId == current.groupId,
        )
        .toList();
    return matches.length == 1 ? matches.single : candidates.first;
  }

  void selectSource(int index, List<VideoStream> streams, VideoStream stream) {
    final changedEpisode = index != _state.currentEpIndex;
    _sourceGeneration++;
    _parsedMaster = null;
    if (changedEpisode) _preload = null;
    _state = _state.copyWith(
      currentEpIndex: index,
      streams: streams,
      currentStream: stream,
      qualities: const [],
      currentQuality: QualityStream.paceholder(),
      audioTracks: const [],
      currentAudioTrack: AudioStream.placeholder(),
      clearSkipTimes: true,
      preloadStarted: changedEpisode ? false : null,
      preloadedSources: changedEpisode ? const [] : null,
      currentTimeStamp: '00:00',
      maxTimeStamp: '00:00',
      sliderValue: 0,
    );
    notifyListeners();
  }

  Future<void> extractCurrentStreamQualities() async {
    final generation = _sourceGeneration;
    final stream = _state.currentStream;
    ParsedHlsMaster? master;
    try {
      master = await parseMasterPlaylist(
        stream.url,
        customHeader: stream.customHeaders,
      ).timeout(const Duration(seconds: 15));
    } catch (error) {
      Logs.player.log(
        '[PLAYER] Using the original stream: ${error.runtimeType}',
      );
    }
    if (generation != _sourceGeneration) return;
    _parsedMaster = master;
    final variants = master?.qualityStreams;
    _state = _state.copyWith(
      qualities: variants != null && variants.isNotEmpty
          ? variants
          : [
              QualityStream(
                url: stream.url,
                resolution: 'default',
                quality: stream.quality,
              ),
            ],
    );
    notifyListeners();
  }

  QualityStream getPreferredQualityStreamFromQualities() {
    final preferred =
        preferredQuality ?? currentUserSettings?.preferredQuality ?? '720p';
    return _state.qualities.firstWhere(
      (variant) => variant.quality == preferred,
      orElse: () => _state.qualities.first,
    );
  }

  /// Update the state of current quality
  void updateCurrentQuality(QualityStream quality) {
    _state = _state.copyWith(currentQuality: quality);
    notifyListeners();
  }

  /// Only publish tracks and selection observed on the current backend.
  void updateAudioTracks(List<AudioStream> tracks, AudioStream? selected) {
    _state = _state.copyWith(
      audioTracks: tracks,
      currentAudioTrack: selected ?? AudioStream.placeholder(),
    );
    notifyListeners();
  }

  /// Toggle control lock
  void toggleControlsLock() {
    _state = _state.copyWith(controlsLocked: !_state.controlsLocked);
    notifyListeners();
  }

  /// Update the state of time stamps
  void updateTimeStamps(String current, String max) {
    _state = _state.copyWith(currentTimeStamp: current, maxTimeStamp: max);
    notifyListeners();
  }

  /// Update slider value
  void updateSliderValue(int val) {
    _state = _state.copyWith(sliderValue: val);
    notifyListeners();
  }

  Future<List<VideoStream>> resolveStreams(int index, {bool refresh = false}) {
    if (!refresh && index == _state.currentEpIndex + 1) {
      if (_state.preloadedSources.isNotEmpty) {
        return Future.value(_state.preloadedSources);
      }
      final pending = _preload;
      if (pending != null) return pending;
    }
    return _fetchStreams(index);
  }

  Future<List<VideoStream>> _fetchStreams(int index) async {
    final episode = epLinks[index];
    final result = <String, VideoStream>{};
    var accepting = true;
    try {
      await SourceManager.instance
          .getStreams(
            selectedSource,
            episode.episodeLink,
            (streams, finished) {
              if (_disposed || !accepting) return;
              for (final stream in streams) {
                if (stream.url.trim().isNotEmpty)
                  result[stream.dedupKey] = stream;
              }
            },
            dub: preferDubs,
            metadata: episode.metadata,
            context: episode.streamContext,
          )
          .timeout(const Duration(seconds: 30));
    } catch (error) {
      Logs.player.log(
        '[PLAYER] Episode stream discovery failed: ${error.runtimeType}',
      );
    } finally {
      accepting = false;
    }
    return result.values.toList(growable: false);
  }

  Future<void> preloadNextEpisode() async {
    if (_state.preloadStarted) return;
    final index = _state.currentEpIndex + 1;
    _state = _state.copyWith(preloadStarted: true, preloadedSources: const []);
    if (index >= epLinks.length) return;
    final pending = _fetchStreams(index);
    _preload = pending;
    final streams = await pending;
    if (!identical(_preload, pending)) return;
    _preload = null;
    _state = _state.copyWith(preloadedSources: streams);
    notifyListeners();
  }

  Future<void> getSkipTimesForCurrentEpisode({double videoDuration = 0}) async {
    if (contentKind == ContentKind.movie) return;
    final generation = _sourceGeneration;
    final malId = altDatabases
        .where((element) => element.database == Databases.mal)
        .firstOrNull
        ?.id;
    final episode = epLinks.elementAtOrNull(_state.currentEpIndex);
    if (malId == null || episode == null) return;
    try {
      final times = await AniSkip().getSkipTimes(
        malId,
        episode.episodeNumber,
        episodeLength: videoDuration / 1000,
      );
      if (times == null || generation != _sourceGeneration) return;
      _state = _state.copyWith(opSkip: times.op, edSkip: times.ed);
      notifyListeners();
    } catch (error) {
      Logs.player.log('[PLAYER] Skip times unavailable: ${error.runtimeType}');
    }
  }

  /// Update subtitle settings
  void updateSubtitleSettings(SubtitleSettings settings) {
    _settingsGeneration++;
    _subtitleSettings = settings;
    notifyListeners();
  }

  /// Update any value from state
  void update(PlayerDataProviderState newState) {
    _state = newState;
    notifyListeners();
  }
}

class PlayerDataProviderState {
  /// All available streams for the episode
  final List<VideoStream> streams;

  /// Currently playing stream
  final VideoStream currentStream;

  /// Control's lock state
  final bool controlsLocked;

  /// Available qualities for current stream
  final List<QualityStream> qualities;

  /// Currently selected quality
  final QualityStream currentQuality;

  /// Available audio tracks
  final List<AudioStream> audioTracks;

  /// Currently playing audio track
  final AudioStream currentAudioTrack;

  /// Current episode index (obviously)
  final int currentEpIndex;

  /// The flag to check if the preload has started
  final bool preloadStarted;

  /// Preloaded sources for next episode
  final List<VideoStream> preloadedSources;

  /// Guess what?! Current time stamp
  final String currentTimeStamp;

  /// yes.. the duration of the video as timestamp
  final String maxTimeStamp;

  /// Preferred server for streaming
  final String preferredServer;

  /// The value for the player progress slider
  final int sliderValue;

  /// Whether subtitle settings have been inited
  final bool subsInited;

  /// Opening skip interval
  final SkipInterval? opSkip;

  /// Ending skip interval
  final SkipInterval? edSkip;

  PlayerDataProviderState({
    required this.streams,
    required this.currentStream,
    required this.controlsLocked,
    required this.qualities,
    required this.currentQuality,
    required this.currentEpIndex,
    required this.preloadStarted,
    required this.preloadedSources,
    required this.currentTimeStamp,
    required this.maxTimeStamp,
    required this.preferredServer,
    required this.sliderValue,
    required this.audioTracks,
    required this.currentAudioTrack,
    this.subsInited = false,
    this.opSkip = null,
    this.edSkip = null,
  });

  PlayerDataProviderState copyWith({
    List<VideoStream>? streams,
    VideoStream? currentStream,
    bool? controlsLocked,
    bool? controlsVisible,
    bool? wakelockEnabled,
    List<QualityStream>? qualities,
    QualityStream? currentQuality,
    int? currentEpIndex,
    bool? preloadStarted,
    List<VideoStream>? preloadedSources,
    String? currentTimeStamp,
    String? maxTimeStamp,
    String? preferredServer,
    int? sliderValue,
    bool? subsInited,
    List<AudioStream>? audioTracks,
    AudioStream? currentAudioTrack,
    SkipInterval? opSkip,
    SkipInterval? edSkip,
    bool clearSkipTimes = false,
  }) {
    return PlayerDataProviderState(
      streams: streams ?? this.streams,
      currentStream: currentStream ?? this.currentStream,
      controlsLocked: controlsLocked ?? this.controlsLocked,
      qualities: qualities ?? this.qualities,
      currentQuality: currentQuality ?? this.currentQuality,
      currentEpIndex: currentEpIndex ?? this.currentEpIndex,
      preloadStarted: preloadStarted ?? this.preloadStarted,
      preloadedSources: preloadedSources ?? this.preloadedSources,
      currentTimeStamp: currentTimeStamp ?? this.currentTimeStamp,
      maxTimeStamp: maxTimeStamp ?? this.maxTimeStamp,
      preferredServer: preferredServer ?? this.preferredServer,
      sliderValue: sliderValue ?? this.sliderValue,
      subsInited: subsInited ?? this.subsInited,
      audioTracks: audioTracks ?? this.audioTracks,
      currentAudioTrack: currentAudioTrack ?? this.currentAudioTrack,
      opSkip: clearSkipTimes ? null : opSkip ?? this.opSkip,
      edSkip: clearSkipTimes ? null : edSkip ?? this.edSkip,
    );
  }
}

class ViewMode {
  final IconData icon;
  final String desc;
  final BoxFit value;

  ViewMode({required this.icon, required this.desc, required this.value});

  static ViewMode get fit => viewModes[0];

  static ViewMode get filled => viewModes[1];

  static ViewMode get cropped => viewModes[2];
}

final List<ViewMode> viewModes = [
  ViewMode(icon: Icons.fit_screen_rounded, desc: "fit", value: BoxFit.contain),
  ViewMode(
    icon: Icons.zoom_out_map_rounded,
    desc: "filled",
    value: BoxFit.fill,
  ),
  ViewMode(icon: Icons.crop_outlined, desc: "cropped", value: BoxFit.cover),
];
