import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mediaUri;

import '../content.dart';

enum DownloadProblem implements Exception {
  rights,
  expired,
  unavailable,
  invalid,
  storage,
  space,
  quality,
  interrupted,
}

String downloadKey(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

/// Store credits and playback metadata, not ephemeral media URLs, request
/// headers, the rest of the catalog, or the caller's local file paths.
ContentData _select(ContentData data, List<String> keys) => {
  for (final key in keys) key: ?data[key],
};

ContentItem offlineItem(ContentItem item) => ContentItem.fromMap({
  ..._select(item.data, const [
    'id',
    'title',
    'originalTitle',
    'provider',
    'providerName',
    'license',
    'url',
    'kind',
    'language',
    'year',
    'poster',
    'duration',
    'authors',
    'artists',
    'genres',
    'chapterCount',
    'episodeCount',
    'externalIds',
  ]),
  if (item.kind == ContentKind.series &&
      item.strings('collections').contains('asian-drama'))
    'collections': const ['asian-drama'],
  'offline': true,
});

ContentUnit offlineUnit(ContentUnit unit) => ContentUnit.fromMap(
  _select(unit.data, [
    'id',
    'provider',
    'number',
    'season',
    'title',
    'url',
    'license',
    'intro',
    'outro',
    'language',
    'release',
    'duration',
    'downloadable',
    'expiresAt',
    'offlineExpiresAt',
    'pageCount',
    if (unit.downloadable && unit.license.isNotEmpty) 'pageCaptions',
    'filler',
  ]),
);

ContentData _sourceInfo(ContentData data) => _select(data, const [
  'id',
  'provider',
  'license',
  'language',
  'format',
  'height',
  'background',
  'downloadable',
  'expiresAt',
  'offlineExpiresAt',
  'label',
  'creditUrl',
]);

DateTime? earlier(DateTime? a, DateTime? b) =>
    a == null || b != null && b.isBefore(a) ? b : a;

DateTime? _expiry(
  ContentData row,
  DateTime? stream,
  DateTime? offline,
  DateTime now,
) {
  if ((row['expiresAt'] != null && stream == null) ||
      (row['offlineExpiresAt'] != null && offline == null)) {
    throw DownloadProblem.expired;
  }
  final until = earlier(stream, offline);
  if (until != null && !until.isAfter(now)) throw DownloadProblem.expired;
  return until;
}

final _manifest = RegExp(r'\.(?:mpd|m3u8?)(?:$|/)', caseSensitive: false);
Uri _media(String value) {
  final uri = mediaUri(value);
  if (uri == null ||
      uri.hasFragment ||
      uri.host.endsWith('.internal') ||
      _manifest.hasMatch(uri.path)) {
    throw DownloadProblem.rights;
  }
  return uri;
}

bool _protected(ContentData data) =>
    (data['drm'] != null && data['drm'] != false) ||
    data['encrypted'] == true ||
    data['playable'] == false;

const videoFormats = {'mp4', 'webm'};
const captionFormats = {'srt', 'vtt', 'ass', 'ssa'};

bool _licensed(ContentSource source) =>
    source.downloadable &&
    source.license.isNotEmpty &&
    !_protected(source.data);

/// User-selectable sources. Unit.downloadable grants chapter access only; it
/// must never turn stream-only qualities into a downloadable video.
List<ContentSource> downloadSources(
  ContentItem item,
  ContentUnit unit,
  DateTime now,
) {
  final choices = <ContentSource>[];
  for (final source in unit.sources) {
    if (!_licensed(source) ||
        source.provider != item.provider ||
        !videoFormats.contains(source.format))
      continue;
    try {
      _media(source.url);
      _expiry(source.data, source.expiresAt, source.offlineExpiresAt, now);
      choices.add(source);
    } on DownloadProblem {
      continue;
    }
  }
  return choices..sort((a, b) => b.height.compareTo(a.height));
}

class DownloadAsset {
  DownloadAsset(this.uri, this.format, this.bytes, [this.credit]);
  final Uri uri;
  final String format;
  final int bytes;
  final ContentData? credit;
}

class DownloadPlan {
  DownloadPlan._(this.unit, this.assets, this.expiresAt);
  final ContentUnit unit;
  final List<DownloadAsset> assets;
  final DateTime? expiresAt;
  late final String fingerprint = downloadKey([
    for (final asset in assets) [asset.uri.toString(), asset.format],
  ]);

  factory DownloadPlan.resolve(
    ContentItem item,
    ContentUnit resolved, {
    required String unitId,
    required DateTime now,
    int? height,
    String? sourceId,
  }) {
    if (item.provider.isEmpty ||
        !item.id.startsWith('${item.provider}:') ||
        resolved.provider != item.provider ||
        resolved.id != unitId ||
        unitId.isEmpty ||
        resolved.license.isEmpty ||
        resolved.release?.isAfter(now) == true ||
        _protected(resolved.data)) {
      throw DownloadProblem.rights;
    }
    var expiry = _expiry(
      resolved.data,
      resolved.expiresAt,
      resolved.offlineExpiresAt,
      now,
    );
    final assets = <DownloadAsset>[];
    if (item.readable) {
      final pages = resolved.pages;
      if (!resolved.downloadable ||
          pages.isEmpty ||
          pages.length != (resolved.data['pages'] as List).length ||
          (resolved.integer('pageCount') > 0 &&
              resolved.integer('pageCount') != pages.length)) {
        throw DownloadProblem.rights;
      }
      for (final page in pages) {
        assets.add(DownloadAsset(_media(page), 'image', 0));
      }
    } else {
      final sources = downloadSources(item, resolved, now);
      if (sources.isEmpty) throw DownloadProblem.rights;
      final selected = sources
          .where(
            (s) =>
                (height == null || s.height == height) &&
                (sourceId == null || s.id == sourceId),
          )
          .firstOrNull;
      if (selected == null) throw DownloadProblem.quality;
      expiry = earlier(
        expiry,
        _expiry(
          selected.data,
          selected.expiresAt,
          selected.offlineExpiresAt,
          now,
        ),
      );
      assets.add(
        DownloadAsset(
          _media(selected.url),
          selected.format,
          selected.bytes,
          _sourceInfo(selected.data),
        ),
      );
      for (final row in selected.subtitles) {
        final track = ContentSource.fromMap(row);
        if (!_licensed(track) || !captionFormats.contains(track.format))
          continue;
        try {
          final uri = _media(track.url);
          final end = _expiry(
            row,
            track.expiresAt,
            track.offlineExpiresAt,
            now,
          );
          assets.add(
            DownloadAsset(uri, track.format, track.bytes, _sourceInfo(row)),
          );
          expiry = earlier(expiry, end);
        } on DownloadProblem {
          // Optional tracks have their own URL and grant. Never substitute a remote one.
          continue;
        }
      }
    }
    return DownloadPlan._(offlineUnit(resolved), assets, expiry);
  }
}
