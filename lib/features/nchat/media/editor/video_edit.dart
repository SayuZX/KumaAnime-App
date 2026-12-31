/// Integer seconds, exclusive end. A null end keeps a fractional last second.
final class VideoEdit {
  const VideoEdit({this.start = 0, this.end, this.muted = false});

  factory VideoEdit.read(Map<String, dynamic> metadata) {
    final start = metadata['videoStart'] ?? 0;
    final end = metadata['videoEnd'];
    final muted = metadata['videoMuted'] ?? false;
    if (start is! int ||
        start < 0 ||
        muted is! bool ||
        end != null && (end is! int || end <= start)) {
      throw const FormatException('invalid_video_edit');
    }
    return VideoEdit(start: start, end: end as int?, muted: muted);
  }

  final int start;
  final int? end;
  final bool muted;

  bool get changed => start > 0 || end != null || muted;

  int durationMs(int sourceMs) {
    final stop = end;
    if (start < 0 ||
        start >= (sourceMs / 1000).ceil() ||
        stop != null && (stop > sourceMs ~/ 1000 || stop <= start)) {
      throw const FormatException('invalid_video_edit');
    }
    return (stop == null ? sourceMs : stop * 1000) - start * 1000;
  }

  Map<String, dynamic> get metadata => {
    if (start != 0) 'videoStart': start,
    if (end != null) 'videoEnd': end,
    if (muted) 'videoMuted': true,
  };
}
