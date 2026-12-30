import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';

enum MusicSearchFilter { all, songs, videos, albums, artists, playlists }

enum MusicPlayerStyle {
  classic,
  vinyl,
  minimal,
  lyricsFirst,
  cassette,
  halo,
  polaroid;

  bool get supportsFullBleed => this == classic || this == minimal;
}

enum MusicBackgroundStyle { mesh, blur, gradient, amoled }

class MusicArtist {
  final String id;
  final String name;
  final String thumbnail;
  final String? subscribers;
  final String? description;
  final List<MusicTrack> topSongs;
  final List<MusicAlbum> albums;
  final List<MusicAlbum> singles;
  final List<MusicArtist> relatedArtists;

  const MusicArtist({
    required this.id,
    required this.name,
    this.thumbnail = '',
    this.subscribers,
    this.description,
    this.topSongs = const [],
    this.albums = const [],
    this.singles = const [],
    this.relatedArtists = const [],
  });
}

class MusicAlbum {
  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final String thumbnail;
  final String? year;
  final String? subtitle;
  final bool isPlaylist;
  final int? trackCount;
  final List<MusicTrack> tracks;

  const MusicAlbum({
    required this.id,
    required this.title,
    required this.artist,
    this.artistId,
    this.thumbnail = '',
    this.year,
    this.subtitle,
    this.isPlaylist = false,
    this.trackCount,
    this.tracks = const [],
  });
}

enum MusicShelfKind { related, soundtrack, indonesia, japan }

class MusicShelf {
  final String title;
  final MusicShelfKind? kind;
  final String? subtitle;
  final List<MusicTrack> tracks;
  final List<MusicAlbum> albums;
  final List<MusicArtist> artists;

  const MusicShelf({
    required this.title,
    this.kind,
    this.subtitle,
    this.tracks = const [],
    this.albums = const [],
    this.artists = const [],
  });

  bool get isEmpty => tracks.isEmpty && albums.isEmpty && artists.isEmpty;
}

class MusicSearchResult {
  final String query;
  final List<MusicTrack> songs;
  final List<MusicTrack> videos;
  final List<MusicAlbum> albums;
  final List<MusicArtist> artists;
  final List<MusicAlbum> playlists;
  final String? nextPageToken;
  final List<MusicTrack>? _rankedTracks;

  const MusicSearchResult({
    required this.query,
    this.songs = const [],
    this.videos = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
    this.nextPageToken,
    List<MusicTrack>? rankedTracks,
  }) : _rankedTracks = rankedTracks;

  bool get isEmpty =>
      songs.isEmpty &&
      videos.isEmpty &&
      albums.isEmpty &&
      artists.isEmpty &&
      playlists.isEmpty;

  List<MusicTrack> get allTracks => _rankedTracks ?? [...songs, ...videos];
}

class LyricsLine {
  final int timeMs;
  final String text;

  const LyricsLine({required this.timeMs, required this.text});

  Map<String, dynamic> toMap() => {'t': timeMs, 'l': text};

  factory LyricsLine.fromMap(Map<dynamic, dynamic> map) => LyricsLine(
    timeMs: (map['t'] as num?)?.toInt() ?? 0,
    text: (map['l'] ?? '').toString(),
  );
}

class LyricsData {
  final String trackId;
  final String source;
  final List<LyricsLine> syncedLines;
  final String plainLyrics;
  final bool instrumental;

  const LyricsData({
    required this.trackId,
    required this.source,
    this.syncedLines = const [],
    this.plainLyrics = '',
    this.instrumental = false,
  });

  bool get isSynced => syncedLines.isNotEmpty;

  bool get isEmpty =>
      !instrumental && syncedLines.isEmpty && plainLyrics.trim().isEmpty;

  /// Binary-searches the active lyric index at [positionMs] (with optional offset).
  int activeLineIndex(int positionMs, {int offsetMs = 0}) {
    if (syncedLines.isEmpty) return -1;
    final target = positionMs + offsetMs;
    if (target < syncedLines.first.timeMs) return -1;
    var low = 0;
    var high = syncedLines.length - 1;
    var ans = 0;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (syncedLines[mid].timeMs <= target) {
        ans = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return ans;
  }

  Map<String, dynamic> toMap() => {
    'trackId': trackId,
    'source': source,
    'synced': syncedLines.map((e) => e.toMap()).toList(),
    'plain': plainLyrics,
    'instrumental': instrumental,
  };

  factory LyricsData.fromMap(Map<dynamic, dynamic> map) => LyricsData(
    trackId: (map['trackId'] ?? '').toString(),
    source: (map['source'] ?? '').toString(),
    syncedLines: map['synced'] is List
        ? (map['synced'] as List)
              .whereType<Map>()
              .map(LyricsLine.fromMap)
              .toList()
        : const [],
    plainLyrics: (map['plain'] ?? '').toString(),
    instrumental: map['instrumental'] == true,
  );
}

class MusicArtworkPalette {
  final Color primary;
  final Color secondary;

  const MusicArtworkPalette({required this.primary, required this.secondary});
}

class SleepTimerState {
  final bool active;
  final bool endOfTrack;
  final Duration remaining;
  final double windDownFactor;

  const SleepTimerState({
    this.active = false,
    this.endOfTrack = false,
    this.remaining = Duration.zero,
    this.windDownFactor = 0.0,
  });

  static const idle = SleepTimerState();
}

class MusicMoodChip {
  final String label;
  final String query;
  final String? browseParams;

  const MusicMoodChip({
    required this.label,
    required this.query,
    this.browseParams,
  });
}
