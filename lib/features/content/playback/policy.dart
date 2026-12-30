import 'dart:io';

import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart'
    show safeMediaUri;
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:media_kit/media_kit.dart';

import '../browse/catalog.dart' show playableUnit;
import '../content.dart';

final _unsafe = RegExp(
  r'[\x00-\x20\x7f\\]|%(?:0[ad]|00)',
  caseSensitive: false,
);
final _traversal = RegExp(
  r'(?:^|/)(?:\.|%2e){1,2}(?:/|$)|%2f|%5c',
  caseSensitive: false,
);

/// File URLs are only accepted from ContentDownloads.local, never the wire.
Uri? mediaUri(String value, {required bool offline}) {
  if (value.isEmpty || value.length > 8192 || _unsafe.hasMatch(value))
    return null;
  if (!offline) {
    final uri = safeMediaUri(value);
    return uri == null || !value.startsWith('https://') || uri.hasFragment
        ? null
        : uri;
  }
  if (!value.startsWith('file:///') ||
      value.startsWith('file:////') ||
      _traversal.hasMatch(value))
    return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.hasFragment ||
      uri.authority.isNotEmpty ||
      uri.hasQuery ||
      !uri.hasAbsolutePath ||
      uri.path.endsWith('/'))
    return null;
  try {
    return File.fromUri(uri).isAbsolute ? uri : null;
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  } on UnsupportedError {
    return null;
  }
}

bool adaptiveSource(ContentSource source) =>
    const {'hls', 'dash'}.contains(source.format.toLowerCase());

bool protectedMedia(ContentData row) =>
    row['drm'] != null && row['drm'] != false ||
    row['encrypted'] == true ||
    row['playable'] == false;

/// Metadata and source-page URLs are never playback grants. A resolvable
/// episode still has to pass sourceRejection after the resolver responds.
bool playableEpisode(ContentItem item, ContentUnit unit) {
  if (item.readable ||
      protectedMedia(item.data) ||
      protectedMedia(unit.data) ||
      unit.provider.isNotEmpty && unit.provider != item.provider ||
      !playableUnit(item, unit)) {
    return false;
  }
  if (unit.sources.isEmpty) return unit.pages.isEmpty;
  return unit.sources.any((source) {
    if (source.provider != item.provider) return false;
    final rejection = sourceRejection(source, offline: false);
    return rejection == null ||
        rejection == 'expired' && unit.data['resolvable'] != false;
  });
}

String? sourceRejection(ContentSource source, {required bool offline}) {
  if (source.license.isEmpty ||
      source.provider.isEmpty ||
      protectedMedia(source.data) ||
      offline && !source.downloadable)
    return 'rights';
  if (source.expired ||
      source.data['expiresAt'] != null && source.expiresAt == null)
    return 'expired';
  if (offline &&
      (source.offlineExpiresAt?.isAfter(DateTime.now()) == false ||
          source.data['offlineExpiresAt'] != null &&
              source.offlineExpiresAt == null))
    return 'expired';
  if (!const {'mp4', 'webm'}.contains(source.format.toLowerCase()) &&
      (offline || !adaptiveSource(source)))
    return 'format';
  if (mediaUri(source.url, offline: offline) == null) return 'invalid';
  return null;
}

/// Retain the provider's priority for ties and never mutate its cached list.
List<ContentSource> orderSources(
  List<ContentSource> sources, {
  required bool offline,
  int? preferredHeight,
  String? selected,
}) {
  final seen = <String>{};
  final ordered = <ContentSource>[];
  int rank(ContentSource source) {
    if (source.url == selected) return 0;
    if (adaptiveSource(source) && source.height <= 0) return 1;
    if (preferredHeight == null || source.height == preferredHeight) return 2;
    if (source.height <= 0) return 100000;
    return source.height < preferredHeight
        ? 3 + preferredHeight - source.height
        : 50000 + source.height;
  }

  for (final source in sources) {
    if (sourceRejection(source, offline: offline) != null ||
        !seen.add(source.url))
      continue;
    final index = ordered.indexWhere((other) => rank(other) > rank(source));
    ordered.insert(index == -1 ? ordered.length : index, source);
  }
  return ordered;
}

String languageCode(String? value) {
  final name = value?.trim().toLowerCase() ?? '';
  final code = name.split(RegExp(r'[-_ (]')).first;
  if (name.contains('indonesia') || name.contains('sub indo')) return 'id';
  return switch (code) {
    'in' || 'ind' || 'indo' => 'id',
    'eng' || 'english' || 'inggris' => 'en',
    'jpn' || 'japanese' || 'jepang' => 'ja',
    'zho' || 'chi' || 'chinese' || 'mandarin' => 'zh',
    'kor' || 'korean' || 'korea' => 'ko',
    'und' => '',
    _ => code,
  };
}

String subtitleLanguage(NovaSubtitleTrack track) {
  final code = languageCode(track.language);
  return code.isEmpty ? languageCode(track.label) : code;
}

NovaSubtitleTrack? preferredSubtitle(
  List<NovaSubtitleTrack> tracks,
  String preferred,
) {
  NovaSubtitleTrack? fallback;
  final wanted = languageCode(preferred);
  for (final track in tracks) {
    if (track.isOff) continue;
    final lang = subtitleLanguage(track);
    if (lang.isNotEmpty && lang == wanted) return track;
    if (fallback == null || lang == 'id') fallback = track;
  }
  return fallback;
}

/// Native track ids belong to a single file; a new manifest can reuse them.
AudioTrack? matchingAudioTrack(
  AudioTrack selected,
  Iterable<AudioTrack> tracks,
) {
  if (selected.id == 'auto' || selected.id == 'no') return null;
  final title = selected.title?.trim();
  final language = languageCode(selected.language);
  if (language.isEmpty && (title == null || title.isEmpty)) return null;
  AudioTrack? match;
  for (final track in tracks) {
    if (track.id == 'auto' ||
        track.id == 'no' ||
        track.uri ||
        languageCode(track.language) != language ||
        (title != null && title.isNotEmpty && track.title?.trim() != title)) {
      continue;
    }
    if (match != null) return null;
    match = track;
  }
  return match;
}

class SkipInterval {
  const SkipInterval(this.start, this.prompt);
  final Duration start;
  final NovaSkipPrompt prompt;
  bool contains(Duration position) =>
      position >= start && position < prompt.targetPosition;

  static SkipInterval? parse(
    Object? raw,
    Duration duration,
    NovaSkipKind kind,
    String label,
  ) {
    if (raw is! Map) return null;
    final start = raw['start'];
    final end = raw['end'];
    if (start is! num ||
        end is! num ||
        !start.isFinite ||
        !end.isFinite ||
        start < 0 ||
        end <= start ||
        end > duration.inMilliseconds / 1000)
      return null;
    return SkipInterval(
      Duration(milliseconds: (start * 1000).round()),
      NovaSkipPrompt(
        label: label,
        kind: kind,
        targetPosition: Duration(milliseconds: (end * 1000).round()),
      ),
    );
  }
}

Duration resumePosition(
  int milliseconds,
  Duration duration, {
  required bool completed,
}) => !completed && milliseconds > 0 && milliseconds < duration.inMilliseconds
    ? Duration(milliseconds: milliseconds)
    : Duration.zero;

/// MPV exposes HLS/DASH variants as video tracks on supported builds. Step down
/// promptly under pressure; upgrade one rung only after sustained headroom.
class AdaptiveQuality {
  List<VideoTrack> _ladder = const [];
  int _index = 0;
  Duration? _healthySince, _lastChange;

  List<VideoTrack> get variants => _ladder;
  VideoTrack? get current => _ladder.isEmpty ? null : _ladder[_index];

  void reset(Iterable<VideoTrack> tracks, {int? preferredHeight}) {
    _ladder =
        [
          for (final t in tracks)
            if (t.id != 'auto' &&
                t.id != 'no' &&
                t.albumart != true &&
                t.image != true &&
                ((t.h ?? 0) > 0 || (t.bitrate ?? 0) > 0))
              t,
        ]..sort((a, b) {
          final byHeight = (a.h ?? 0).compareTo(b.h ?? 0);
          return byHeight != 0
              ? byHeight
              : (a.bitrate ?? 0).compareTo(b.bitrate ?? 0);
        });
    _index = _ladder.lastIndexWhere(
      (t) => (t.h ?? 0) > 0 && t.h! <= (preferredHeight ?? 720),
    );
    if (_index < 0) _index = 0;
    _lastChange = _healthySince = null;
  }

  VideoTrack? sample({
    required Duration now,
    required Duration ahead,
    required bool stalled,
  }) {
    if (_ladder.length < 2) return null;
    if (stalled || ahead < const Duration(seconds: 12)) _healthySince = null;
    if (_lastChange != null && now - _lastChange! < const Duration(seconds: 8))
      return null;
    if (stalled && _index > 0) {
      _index--;
    } else if (!stalled &&
        ahead >= const Duration(seconds: 12) &&
        _index < _ladder.length - 1) {
      _healthySince ??= now;
      if (now - _healthySince! < const Duration(seconds: 20)) return null;
      _index++;
    } else {
      return null;
    }
    _lastChange = now;
    _healthySince = null;
    return current;
  }
}
