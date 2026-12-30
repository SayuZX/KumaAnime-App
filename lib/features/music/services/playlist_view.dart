import 'package:kumaanime/core/music/catalog.dart';

enum PlaylistSort { manual, title, artist, newest, oldest }

/// Sorting and filtering are views, not edits. Keep original positions so a
/// removal targets the selected occurrence even when a song appears twice.
class PlaylistView {
  PlaylistView(
    List<MusicTrack> source, {
    String query = '',
    PlaylistSort sort = PlaylistSort.manual,
  }) {
    final text = query.trim().toLowerCase();
    if (text.isEmpty && sort == PlaylistSort.manual) {
      tracks = source;
      return;
    }
    final words = text.isEmpty ? const <String>[] : text.split(RegExp(r'\s+'));
    final positions = <int>[];
    for (var i = 0; i < source.length; i++) {
      final track = source[i];
      if (words.isNotEmpty &&
          !words.every(
            '${track.title} ${track.artist}'.toLowerCase().contains,
          )) {
        continue;
      }
      positions.add(i);
    }
    if (sort != PlaylistSort.manual) {
      final alphabetical =
          sort == PlaylistSort.title || sort == PlaylistSort.artist;
      final labels = alphabetical
          ? {
              for (final i in positions)
                i:
                    (sort == PlaylistSort.title
                            ? source[i].title
                            : source[i].artist)
                        .toLowerCase(),
            }
          : null;
      positions.sort((a, b) {
        int comparison;
        if (labels != null) {
          comparison = labels[a]!.compareTo(labels[b]!);
        } else {
          final left = source[a].addedAt;
          final right = source[b].addedAt;
          // Legacy playlists have no timestamps. Keep their relative order
          // after dated songs; never invent a date on first launch.
          if (left == null || right == null) {
            comparison = left == right
                ? 0
                : left == null
                ? 1
                : -1;
          } else {
            comparison = sort == PlaylistSort.newest
                ? right.compareTo(left)
                : left.compareTo(right);
          }
        }
        return comparison != 0 ? comparison : a.compareTo(b);
      });
    }
    _positions = positions;
    tracks = [for (final index in positions) source[index]];
  }

  late final List<MusicTrack> tracks;
  List<int>? _positions;
  int originalIndex(int index) => _positions?[index] ?? index;
}
