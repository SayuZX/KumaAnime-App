// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';

class SettingsModal {
  /// Skip duration in seconds for the player [defaults to 10 seconds]
  final int? skipDuration;

  /// Mega skip duration in seconds for the player [defaults to 85 seconds]
  final int? megaSkipDuration;

  final bool? enableMegaSkip;

  /// Show detailed errors as in-app notifications (defaults to false).
  final bool? showErrors;

  /// Enable pre-release update notifications [defaults to false]
  final bool? receivePreReleases;

  /// AMOLED background for dark mode [defaults to false]
  final bool? amoledBackground;

  /// Preferred quality for the player [defaults to 720p]
  final String? preferredQuality; // 1080p | 720p |480p | 360p as string

  /// The trasparency of the homescreen navbar
  final double? navbarTranslucency; //value from 0 to 1

  /// Enable faster downloads using increased batch size [defaults to false]
  final bool? fasterDownloads;

  /// Preferred source provider for playback [defaults to most stable provider available]
  final String? preferredProvider;

  /// App's dark mode state [defaults to true]
  final bool? darkMode;

  final String? themeMode;

  /// Use material you theming (just the pallette) [defaults to false]
  final bool? materialTheme;

  /// Dev access [defaults to false]
  final bool? isDev;

  /// The preferred download path for anime/banner downloads [defaults to the OS download path]
  final String? downloadPath;

  /// The preferred database provider (SIMKL/MAL/AL) [defaults to Anilist]
  final Databases? database;

  /// Enable extra speed options in player (4x,5x,8x,10x) [defaults to false]
  final bool? enableSuperSpeeds;

  /// Download items one by one instead of parallel downloads [defaults to false]
  final bool? useQueuedDownloads;

  /// Use frameless window (Windows only, not used rn)
  final bool? useFramelessWindow;

  /// Enable double tap to skip in player (Not available for desktops) [defaults to true]
  final bool? doubleTapToSkip;

  /// Use native titles (japanese/korean) when available instead of romaji/english [defaults to false]
  final bool? nativeTitle;

  /// Enable picture in picture mode on minimize (Not available for desktops) [defaults to false]
  final bool? enablePipOnMinimize;

  /// Automatically skip opening and ending themes [defaults to false]
  final bool? autoOpEdSkip;

  /// Enable logging throughout the app [defaults to false]
  final bool? enableLogging;

  /// Tap and Hold to speed up the player [defaults to true]
  final bool? enableHoldToSpeedUp;

  /// Enable volume and brightness gestures in player screen
  final bool? enablePlayerGestures;

  /// Use the old navbar instead of the new one (Not available for desktops) [defaults to false]
  final bool? useOldNavbar;

  /// Language code for the app interface [defaults to en]
  final String? locale;

  final int? accentColorValue;
  final String? accentTheme;
  final double? filmGridScale;
  final int? filmGridColumns;
  final String? fontFamily;
  final double? textScale;
  final bool? reduceMotion;
  final double? animationIntensity;
  final bool? autoReduceOnLowBattery;
  final String? listLayout;
  final String? seekbarStyle;
  final double? cardScale;
  final bool? heroBlur;
  final bool? hardwareAcceleration;
  final int? bufferSizeMs;
  final bool? resumePlayback;
  final bool? autoPlayNext;
  final int? autoPlayCountdown;
  final String? playerOrientation;
  final bool? notifyNewEpisode;
  final bool? notifyNews;
  final String? updateCheckFrequency;
  final bool? notifyDownloadComplete;
  final int? maxCacheSizeMb;
  final bool? autoClearCacheOnExit;
  final bool? showAdultContent;
  final List<String>? blockedGenres;
  final bool? highContrast;
  final double? touchTargetScale;
  final bool? hapticFeedback;
  final bool? watchHistoryEnabled;
  final bool? appLockEnabled;
  final bool? screenshotProtection;
  final double? playerLayoutScale;
  final String? audioOutputDevice;
  final double? audioVolume;
  final bool? isMuted;
  final int? audioSyncDelay;
  final bool? autoFollowDefaultAudioDevice;

  SettingsModal({
    this.megaSkipDuration,
    this.enableMegaSkip,
    this.skipDuration,
    this.showErrors,
    this.receivePreReleases,
    this.amoledBackground,
    this.preferredQuality,
    this.navbarTranslucency,
    this.fasterDownloads,
    this.preferredProvider,
    this.darkMode,
    this.themeMode,
    this.materialTheme,
    this.isDev,
    this.downloadPath,
    this.database,
    this.enableSuperSpeeds,
    this.useQueuedDownloads,
    this.useFramelessWindow,
    this.doubleTapToSkip,
    this.nativeTitle,
    this.enablePipOnMinimize,
    this.autoOpEdSkip,
    this.enableLogging,
    this.enableHoldToSpeedUp,
    this.enablePlayerGestures,
    this.useOldNavbar,
    this.locale,
    this.accentColorValue,
    this.accentTheme,
    this.filmGridScale,
    this.filmGridColumns,
    this.fontFamily,
    this.textScale,
    this.reduceMotion,
    this.animationIntensity,
    this.autoReduceOnLowBattery,
    this.listLayout,
    this.seekbarStyle,
    this.cardScale,
    this.heroBlur,
    this.hardwareAcceleration,
    this.bufferSizeMs,
    this.resumePlayback,
    this.autoPlayNext,
    this.autoPlayCountdown,
    this.playerOrientation,
    this.notifyNewEpisode,
    this.notifyNews,
    this.updateCheckFrequency,
    this.notifyDownloadComplete,
    this.maxCacheSizeMb,
    this.autoClearCacheOnExit,
    this.showAdultContent,
    this.blockedGenres,
    this.highContrast,
    this.touchTargetScale,
    this.hapticFeedback,
    this.watchHistoryEnabled,
    this.appLockEnabled,
    this.screenshotProtection,
    this.playerLayoutScale,
    this.audioOutputDevice,
    this.audioVolume,
    this.isMuted,
    this.audioSyncDelay,
    this.autoFollowDefaultAudioDevice,
  });

  factory SettingsModal.fromMap(Map<dynamic, dynamic> map) {
    return SettingsModal(
      megaSkipDuration: map['megaSkipDuration'] ?? 85,
      enableMegaSkip: map['enableMegaSkip'] ?? true,
      skipDuration: map['skipDuration'] ?? 10,
      showErrors: map['showErrors'] ?? false,
      receivePreReleases: map['receivePreReleases'] ?? false,
      amoledBackground: map['amoledBackground'] ?? false,
      preferredQuality: map['preferredQuality'] ?? "720p",
      navbarTranslucency: map['navbarTranslucency'] ?? 1.0,
      fasterDownloads: map['fasterDownloads'] ?? false,
      preferredProvider: map['preferredProvider'] ?? null,
      darkMode: map['darkMode'] ?? true,
      themeMode: map['themeMode'],
      materialTheme: map['materialTheme'] ?? false,
      isDev: map['isDev'] ?? false,
      downloadPath: map[
          'downloadPath'], // No default value since we can assign them at runtime according to OS
      database: DatabaseFromString.getDb(map['database'] ?? "anilist"),
      enableSuperSpeeds: map['enableSuperSpeeds'] ?? false,
      useQueuedDownloads: map['useQueuedDownloads'] ?? false,
      useFramelessWindow: map['useFramelessWindow'] ?? false,
      doubleTapToSkip: map['doubleTapToSkip'] ?? true,
      nativeTitle: map['nativeTitle'] ?? false,
      enablePipOnMinimize: map['enablePipOnMinimize'] ?? false,
      autoOpEdSkip: map['autoOpEdSkip'] ?? false,
      enableLogging: map['enableLogging'] ?? false,
      enableHoldToSpeedUp: map['enableHoldToSpeedUp'] ?? true,
      enablePlayerGestures: map['enablePlayerGestures'] ?? false,
      useOldNavbar: map['useOldNavbar'] ?? false,
      locale: map['locale'] ?? 'en',
      accentColorValue: map['accentColorValue'],
      accentTheme: map['accentTheme'],
      filmGridScale: (map['filmGridScale'] as num?)?.toDouble() ?? 1.0,
      filmGridColumns: map['filmGridColumns'] ?? 2,
      fontFamily: map['fontFamily'] ?? 'NotoSans',
      textScale: (map['textScale'] as num?)?.toDouble() ?? 1.0,
      reduceMotion: map['reduceMotion'] ?? false,
      animationIntensity:
          (map['animationIntensity'] as num?)?.toDouble() ?? 1.0,
      autoReduceOnLowBattery: map['autoReduceOnLowBattery'] ?? true,
      listLayout: map['listLayout'] ?? 'grid',
      seekbarStyle: map['seekbarStyle'] ?? 'standard',
      cardScale: (map['cardScale'] as num?)?.toDouble() ?? 1.0,
      heroBlur: map['heroBlur'] ?? true,
      hardwareAcceleration: map['hardwareAcceleration'] ?? true,
      bufferSizeMs: map['bufferSizeMs'] ?? 120000,
      resumePlayback: map['resumePlayback'] ?? true,
      autoPlayNext: map['autoPlayNext'] ?? true,
      autoPlayCountdown: map['autoPlayCountdown'] ?? 10,
      playerOrientation: map['playerOrientation'] ?? 'auto',
      notifyNewEpisode: map['notifyNewEpisode'] ?? false,
      notifyNews: map['notifyNews'] ?? false,
      updateCheckFrequency: map['updateCheckFrequency'] ?? 'off',
      notifyDownloadComplete: map['notifyDownloadComplete'] ?? true,
      maxCacheSizeMb: map['maxCacheSizeMb'] ?? 512,
      autoClearCacheOnExit: map['autoClearCacheOnExit'] ?? false,
      showAdultContent: map['showAdultContent'] ?? false,
      blockedGenres:
          (map['blockedGenres'] as List?)?.map((e) => e.toString()).toList() ??
              [],
      highContrast: map['highContrast'] ?? false,
      touchTargetScale: (map['touchTargetScale'] as num?)?.toDouble() ?? 1.0,
      hapticFeedback: map['hapticFeedback'] ?? true,
      watchHistoryEnabled: map['watchHistoryEnabled'] ?? true,
      appLockEnabled: map['appLockEnabled'] ?? false,
      screenshotProtection: map['screenshotProtection'] ?? false,
      playerLayoutScale: (map['playerLayoutScale'] as num?)?.toDouble() ?? 1.0,
      audioOutputDevice: map['audioOutputDevice'] ?? 'default',
      audioVolume: (map['audioVolume'] as num?)?.toDouble() ?? 1.0,
      isMuted: map['isMuted'] ?? false,
      audioSyncDelay: (map['audioSyncDelay'] as num?)?.toInt() ?? 0,
      autoFollowDefaultAudioDevice: map['autoFollowDefaultAudioDevice'] ?? true,
    );
  }

  Map<dynamic, dynamic> toMap() {
    return {
      'playerLayoutScale': playerLayoutScale,
      'audioOutputDevice': audioOutputDevice,
      'audioVolume': audioVolume,
      'isMuted': isMuted,
      'audioSyncDelay': audioSyncDelay,
      'autoFollowDefaultAudioDevice': autoFollowDefaultAudioDevice,
      'skipDuration': skipDuration,
      'megaSkipDuration': megaSkipDuration,
      'enableMegaSkip': enableMegaSkip,
      'showErrors': showErrors,
      'receivePreReleases': receivePreReleases,
      'amoledBackground': amoledBackground,
      'preferredQuality': preferredQuality,
      'navbarTranslucency': navbarTranslucency,
      'fasterDownloads': fasterDownloads,
      'preferredProvider': preferredProvider,
      'darkMode': darkMode,
      'themeMode': themeMode,
      'materialTheme': materialTheme,
      'isDev': isDev,
      'downloadPath': downloadPath,
      'database': database?.name,
      'enableSuperSpeeds': enableSuperSpeeds,
      'useQueuedDownloads': useQueuedDownloads,
      'useFramelessWindow': useFramelessWindow,
      'doubleTapToSkip': doubleTapToSkip,
      'nativeTitle': nativeTitle,
      'enablePipOnMinimize': enablePipOnMinimize,
      'autoOpEdSkip': autoOpEdSkip,
      'enableLogging': enableLogging,
      'enableHoldToSpeedUp': enableHoldToSpeedUp,
      'enablePlayerGestures': enablePlayerGestures,
      'useOldNavbar': useOldNavbar,
      'locale': locale,
      'accentColorValue': accentColorValue,
      'accentTheme': accentTheme,
      'filmGridScale': filmGridScale,
      'filmGridColumns': filmGridColumns,
      'fontFamily': fontFamily,
      'textScale': textScale,
      'reduceMotion': reduceMotion,
      'animationIntensity': animationIntensity,
      'autoReduceOnLowBattery': autoReduceOnLowBattery,
      'listLayout': listLayout,
      'seekbarStyle': seekbarStyle,
      'cardScale': cardScale,
      'heroBlur': heroBlur,
      'hardwareAcceleration': hardwareAcceleration,
      'bufferSizeMs': bufferSizeMs,
      'resumePlayback': resumePlayback,
      'autoPlayNext': autoPlayNext,
      'autoPlayCountdown': autoPlayCountdown,
      'playerOrientation': playerOrientation,
      'notifyNewEpisode': notifyNewEpisode,
      'notifyNews': notifyNews,
      'updateCheckFrequency': updateCheckFrequency,
      'notifyDownloadComplete': notifyDownloadComplete,
      'maxCacheSizeMb': maxCacheSizeMb,
      'autoClearCacheOnExit': autoClearCacheOnExit,
      'showAdultContent': showAdultContent,
      'blockedGenres': blockedGenres,
      'highContrast': highContrast,
      'touchTargetScale': touchTargetScale,
      'hapticFeedback': hapticFeedback,
      'watchHistoryEnabled': watchHistoryEnabled,
      'appLockEnabled': appLockEnabled,
      'screenshotProtection': screenshotProtection,
    };
  }
}

class UserPreferencesModal {
  final EpisodeViewModes? episodesViewMode;
  final SubtitleSettings? subtitleSettings;
  final bool? preferDubs;
  final bool? searchPageListMode;

  UserPreferencesModal({
    this.episodesViewMode,
    this.subtitleSettings,
    this.preferDubs,
    this.searchPageListMode,
  });

  factory UserPreferencesModal.fromMap(Map<dynamic, dynamic> map) {
    return UserPreferencesModal(
      episodesViewMode: getViewModeEnum(map['episodesViewMode'] ?? 0),
      subtitleSettings: map['subtitleSettings'] != null
          ? SubtitleSettings.fromMap(map['subtitleSettings'])
          : const SubtitleSettings(),
      preferDubs: map['preferDubs'] ?? false,
      searchPageListMode: map['searchPageListMode'] ?? false,
    );
  }

  factory UserPreferencesModal.defaults() {
    return UserPreferencesModal(
      episodesViewMode: EpisodeViewModes.list,
      preferDubs: false,
      searchPageListMode: false,
      subtitleSettings: const SubtitleSettings(),
    );
  }

  Map<dynamic, dynamic> toMap() {
    return {
      'episodesViewMode':
          episodesViewMode != null ? getViewModeIndex(episodesViewMode!) : null,
      'subtitleSettings': subtitleSettings?.toMap(),
      'preferDubs': preferDubs,
      'searchPageListMode': searchPageListMode,
    };
  }

  // The persisted order predates the enum's declaration order.
  static const _viewModes = [
    EpisodeViewModes.list,
    EpisodeViewModes.grid,
    EpisodeViewModes.tile,
  ];

  static EpisodeViewModes getViewModeEnum(int modeIndex) {
    if (modeIndex < 0 || modeIndex >= _viewModes.length) {
      throw Exception('Unknown index for episode view mode enum');
    }
    return _viewModes[modeIndex];
  }

  static int getViewModeIndex(EpisodeViewModes mode) => _viewModes.indexOf(mode);
}

class AnimeSpecificPreference {
  final String? manualSearchQuery;
  final String? preferredProvider;
  final String? sourceAnimeId;
  final String? sourceAnimeTitle;
  final String? sourceAnimeProvider;

  AnimeSpecificPreference({
    this.manualSearchQuery,
    this.preferredProvider,
    this.sourceAnimeId,
    this.sourceAnimeTitle,
    this.sourceAnimeProvider,
  });

  @override
  String toString() =>
      'AnimeSpecificPreference(manualSearchQuery: $manualSearchQuery, preferredProvider: $preferredProvider, sourceAnimeId: $sourceAnimeId, sourceAnimeTitle: $sourceAnimeTitle, sourceAnimeProvider: $sourceAnimeProvider)';

  AnimeSpecificPreference copyWith({
    String? manualSearchQuery,
    String? preferredProvider,
    String? sourceAnimeId,
    String? sourceAnimeTitle,
    String? sourceAnimeProvider,
  }) {
    return AnimeSpecificPreference(
      manualSearchQuery: manualSearchQuery ?? this.manualSearchQuery,
      preferredProvider: preferredProvider ?? this.preferredProvider,
      sourceAnimeId: sourceAnimeId ?? this.sourceAnimeId,
      sourceAnimeTitle: sourceAnimeTitle ?? this.sourceAnimeTitle,
      sourceAnimeProvider: sourceAnimeProvider ?? this.sourceAnimeProvider,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'manualSearchQuery': manualSearchQuery,
      'preferredProvider': preferredProvider,
      'sourceAnimeId': sourceAnimeId,
      'sourceAnimeTitle': sourceAnimeTitle,
      'sourceAnimeProvider': sourceAnimeProvider,
    };
  }

  factory AnimeSpecificPreference.fromMap(Map<String, dynamic> map) {
    return AnimeSpecificPreference(
      manualSearchQuery: map['manualSearchQuery'] as String?,
      preferredProvider: map['preferredProvider'] as String?,
      sourceAnimeId: map['sourceAnimeId'] as String?,
      sourceAnimeTitle: map['sourceAnimeTitle'] as String?,
      sourceAnimeProvider: map['sourceAnimeProvider'] as String?,
    );
  }

  String toJson() => json.encode(toMap());

  factory AnimeSpecificPreference.fromJson(String source) =>
      AnimeSpecificPreference.fromMap(
          json.decode(source) as Map<String, dynamic>);
}
