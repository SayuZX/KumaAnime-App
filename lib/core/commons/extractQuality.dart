// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:async';

import 'package:kumaanime/core/anime/providers/streamResilience.dart';

class ParsedHlsMaster {
  final List<QualityStream> qualityStreams;
  final List<AudioStream> audioStreams;

  const ParsedHlsMaster(
      {required this.audioStreams, required this.qualityStreams});

  factory ParsedHlsMaster.defaultStream(String streamUrl) {
    return ParsedHlsMaster(audioStreams: [], qualityStreams: [
      QualityStream(quality: "default", url: streamUrl, resolution: "??"),
    ]);
  }

  /// True when audio lives in its own rendition instead of being muxed into the
  /// video variants. Such variants are video-only, so the audio rendition has to
  /// be attached to the player explicitly or playback is silent.
  bool get hasSeparateAudio => audioStreams.isNotEmpty;

  /// The rendition belonging to [groupId], falling back to the first available
  /// one so a variant referencing an undeclared group still gets audio.
  AudioStream? audioForGroup(String? groupId) {
    if (audioStreams.isEmpty) return null;
    if (groupId == null || groupId.isEmpty) return audioStreams.first;
    return audioStreams.firstWhere(
      (a) => a.groupId == groupId,
      orElse: () => audioStreams.first,
    );
  }
}

class AudioStreamBuilder {
  String? language;
  String? url;
  String? name;
  String? channels;
  String? groupId;

  /// Only the URI is truly required: every other attribute is optional per
  /// RFC 8216, and dropping a rendition because it lacks LANGUAGE or CHANNELS
  /// is what leaves those streams silent.
  AudioStream build() {
    if (url == null || url!.isEmpty) {
      throw Exception("The audio rendition has no URI");
    }
    return AudioStream(
      groupId: groupId ?? '',
      name: name ?? 'Audio',
      url: url!,
      language: language ?? 'und',
      channels: channels ?? '2',
    );
  }

  void addGroupId(String groupId) => this.groupId = groupId;

  void addChannels(String channels) => this.channels = channels;

  void addName(String name) => this.name = name;

  void addUrl(String url) => this.url = url;

  void addLanguage(String language) => this.language = language;
}

class AudioStream {
  final String language;
  final String url;
  final String name;
  final String channels;
  final String groupId;

  /// Opaque, source-scoped identity supplied by the active playback backend.
  final String? backendId;

  const AudioStream({
    required this.groupId,
    required this.name,
    required this.url,
    required this.language,
    required this.channels,
    this.backendId,
  });

  factory AudioStream.placeholder() {
    return AudioStream(
        groupId: "who cares",
        name: "mic testing!",
        url: "placeholder",
        language: "english",
        channels: "stereo");
  }

  @override
  String toString() {
    return 'AudioStream(language: $language, url: $url, name: $name, channels: $channels, groupId: $groupId)';
  }
}

class QualityStream {
  String quality;
  String url;
  String resolution;
  String? audioGroup;
  int? bandwidth;

  QualityStream({
    required this.quality,
    required this.url,
    required this.resolution,
    this.audioGroup,
    this.bandwidth,
  });

  factory QualityStream.paceholder() {
    return QualityStream(quality: "unset", url: "unknown", resolution: "0x0");
  }

  Map<String, dynamic> toMap() {
    return {
      'quality': quality,
      'url': url,
      'resolution': resolution,
      'audioGroup': audioGroup,
      'bandwidth': bandwidth,
    };
  }

  @override
  String toString() {
    return 'QualityStream(quality: $quality, url: $url, resolution: $resolution, audioGroup: $audioGroup, bandwidth: $bandwidth)';
  }
}

class QualityStreamBuilder {
  String? quality;
  String? url;
  String? resolution;
  String? audioGroup;
  int? bandwidth;

  void addResolution(String resolution) => this.resolution = resolution;
  void addUrl(String url) => this.url = url;
  void addQuality(String quality) => this.quality = quality;
  void addBandwidth(int bandwidth) => this.bandwidth = bandwidth;
  void addAudioGroup(String audioGroup) => this.audioGroup = audioGroup;

  QualityStream build() {
    if (quality == null || url == null || resolution == null) {
      print("res: $resolution, url: $url, quality: $quality");
      throw Exception(
          "One of the required arguments for the QualityStream was received as null");
    }
    return QualityStream(
        quality: quality!,
        url: url!,
        resolution: resolution!,
        audioGroup: audioGroup,
        bandwidth: bandwidth);
  }
}

Future<bool> isM3u8Playlist(String url,
    {Map<String, String>? customHeader = null}) async {
  if (url.contains("googlevideo.com") || url.contains("blogger.com"))
    return false;
  if (url.toLowerCase().split('?').firstOrNull?.endsWith(".m3u8") ?? false)
    return true;

  try {
    final Map<String, String> headers = {
      'User-Agent': StreamResilience.defaultUserAgent,
      ...?customHeader,
      "Range": "bytes=0-8192"
    };

    final res = await StreamResilience.get(
      url,
      headers: headers,
      timeout: const Duration(seconds: 8),
      maxAttempts: 2,
      preferDoh: false,
    );

    if (res.statusCode < 200 || res.statusCode >= 300) {
      return false;
    }

    final lines = res.body.trim().split("\n").where((e) => e.isNotEmpty);
    return lines.isNotEmpty && lines.first.trim() == "#EXTM3U";
  } catch (e) {
    return false;
  }
}

Future<ParsedHlsMaster> parseMasterPlaylist(String streamUrl,
    {Map<String, String>? customHeader = null}) async {
  if (!await isM3u8Playlist(streamUrl, customHeader: customHeader)) {
    throw Exception("Not a valid m3u8 playlist");
  }

  final res = await StreamResilience.get(
    streamUrl,
    headers: customHeader,
    timeout: const Duration(seconds: 10),
    maxAttempts: 2,
    preferDoh: false,
  );
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw Exception("Playlist returned HTTP ${res.statusCode}");
  }
  return parseHlsMasterContent(res.body, streamUrl);
}

/// Splits an HLS attribute list on commas that sit outside of quoted values, so
/// attributes such as `URI="a.m3u8?x=1,y=2"` survive intact.
List<String> _splitAttributes(String attributeList) {
  final parts = <String>[];
  final buffer = StringBuffer();
  bool quoted = false;

  for (final rune in attributeList.runes) {
    final char = String.fromCharCode(rune);
    if (char == '"') {
      quoted = !quoted;
      continue;
    }
    if (char == ',' && !quoted) {
      parts.add(buffer.toString().trim());
      buffer.clear();
      continue;
    }
    buffer.write(char);
  }
  if (buffer.isNotEmpty) parts.add(buffer.toString().trim());

  return parts.where((e) => e.isNotEmpty).toList();
}

/// Splits a single `KEY=VALUE` attribute at the *first* `=` only, keeping query
/// strings and signed-URL tokens in the value where they belong.
MapEntry<String, String>? _splitAttribute(String attribute) {
  final idx = attribute.indexOf('=');
  if (idx <= 0) return null;
  return MapEntry(
    attribute.substring(0, idx).trim(),
    attribute.substring(idx + 1).trim(),
  );
}

/// Parses the body of an HLS master playlist.
///
/// Kept separate from the network fetch so playlist shapes can be tested
/// directly. [streamUrl] is only used to resolve relative URIs.
ParsedHlsMaster parseHlsMasterContent(String content, String streamUrl) {
  final List<AudioStream> audioStreams = [];
  final List<QualityStream> qualityStreams = [];

  String resolve(String link) {
    final trimmed = link.trim().replaceAll('"', '');
    if (trimmed.startsWith('http')) return trimmed;
    try {
      return Uri.parse(streamUrl).resolve(trimmed).toString();
    } catch (_) {
      return "${_makeBaseLink(streamUrl)}/$trimmed";
    }
  }

  final lines = content
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  for (int i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith("#")) continue;

    if (line.startsWith("#EXT-X-MEDIA:") && line.contains("TYPE=AUDIO")) {
      final asb = AudioStreamBuilder();
      for (final attribute
          in _splitAttributes(line.substring(line.indexOf(':') + 1))) {
        final kv = _splitAttribute(attribute);
        if (kv == null) continue;
        switch (kv.key) {
          case "GROUP-ID":
            asb.addGroupId(kv.value);
          case "LANGUAGE":
            asb.addLanguage(kv.value);
          case "CHANNELS":
            asb.addChannels(kv.value);
          case "NAME":
            asb.addName(kv.value);
          case "URI":
            asb.addUrl(resolve(kv.value));
        }
      }

      // A rendition without a URI is muxed into the variants already.
      if (asb.url != null && asb.url!.isNotEmpty) {
        try {
          audioStreams.add(asb.build());
        } catch (e) {
          print("Skipping unusable audio rendition: $e");
        }
      }
      continue;
    }

    if (!line.startsWith("#EXT-X-STREAM-INF")) continue;

    final qsb = QualityStreamBuilder();
    for (final attribute
        in _splitAttributes(line.substring(line.indexOf(':') + 1))) {
      final kv = _splitAttribute(attribute);
      if (kv == null) continue;
      switch (kv.key) {
        case "BANDWIDTH":
          final bw = int.tryParse(kv.value);
          if (bw != null) qsb.addBandwidth(bw);
        case "RESOLUTION":
          qsb.addResolution(kv.value);
        case "AUDIO":
          qsb.addAudioGroup(kv.value);
      }
    }

    // The URI is on the next non-comment line; guard against a truncated tail.
    int uriIndex = i + 1;
    while (uriIndex < lines.length && lines[uriIndex].startsWith('#')) {
      uriIndex++;
    }
    if (uriIndex >= lines.length) break;

    qsb.addUrl(resolve(lines[uriIndex]));

    final quality = qsb.resolution != null && qsb.resolution!.contains('x')
        ? "${qsb.resolution!.split('x')[1]}p"
        : "default";
    qsb.addQuality(quality);

    try {
      qualityStreams.add(qsb.build());
    } catch (e) {
      print("Skipping unusable variant: $e");
    }

    i = uriIndex;
  }

  // It should be a static stream
  if (qualityStreams.isEmpty) {
    print("The stream is of static quality.");
    return ParsedHlsMaster(
      audioStreams: audioStreams,
      qualityStreams: [
        QualityStream(quality: "default", url: streamUrl, resolution: "??")
      ],
    );
  }

  return ParsedHlsMaster(
      audioStreams: audioStreams, qualityStreams: qualityStreams);
}

String _makeBaseLink(String uri) {
  final split = uri.split('/');
  split.removeLast();
  return split.join('/');
}
