import 'package:kumaanime/core/music/providers/audio_source.dart';

typedef MusicRequestMetadata = ({
  int? releaseYear,
  String? genre,
  String? description,
});

/// Catalog IDs and private audio references never substitute for each other.
class MusicTrack {
  const MusicTrack._({
    required this.id,
    required this.title,
    required this.artist,
    required this.seconds,
    required this.isYouTube,
    AudioSource? audio,
    this.art = '',
    this.artistId,
    this.albumId,
    this.albumTitle,
    this.explicit = false,
    this.isVideo = false,
    this.description = '',
    this.language = '',
    this.publishedAt,
    this.addedAt,
    this.fetchedAt,
    this.official = false,
    this.madeForKids = false,
  }) : _audio = audio;

  final AudioSource? _audio;
  bool get isNative => _audio != null;
  bool get playable => isNative || isYouTube;
  Uri? get audioUri => _audio?.uri;

  final String id, title, artist, art, description, language;
  final int seconds;
  final String? artistId, albumId, albumTitle;
  final bool isYouTube, explicit, isVideo, official, madeForKids;
  final DateTime? publishedAt, addedAt, fetchedAt;

  static final _youtubeId = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  static final _storedId = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  static final _controls = RegExp(r'[\x00-\x1F\x7F-\x9F]');
  static const metadataLifetime = Duration(days: 30);

  String get provider =>
      _audio?.provider ?? (isYouTube ? 'youtube' : 'unavailable');
  Uri get source =>
      isYouTube ? Uri.https('www.youtube.com', '/watch', {'v': id}) : Uri();

  static String _sanitizeArt(String raw) {
    if (raw.isEmpty || raw.length > 2048) return '';
    final art = Uri.tryParse(raw);
    return art != null &&
            art.isScheme('https') &&
            art.host.isNotEmpty &&
            art.userInfo.isEmpty
        ? raw
        : '';
  }

  factory MusicTrack.audio({
    required Uri uri,
    required String title,
    String artist = '',
    String art = '',
    int seconds = 0,
    String? albumTitle,
  }) {
    final audio = AudioSource.parse(uri);
    final name = title.replaceAll(_controls, ' ').trim();
    final performer = artist.replaceAll(_controls, ' ').trim();
    if (audio == null ||
        name.isEmpty ||
        name.length > 512 ||
        performer.length > 512) {
      throw const FormatException('Invalid audio source');
    }
    return MusicTrack._(
      id: audio.id,
      isYouTube: false,
      audio: audio,
      title: name,
      artist: performer,
      art: audio.artwork(art),
      seconds: seconds > 0 ? seconds : 0,
      albumTitle: albumTitle?.replaceAll(_controls, ' ').trim(),
    );
  }

  static MusicTrack? youtube({
    required String videoId,
    required String title,
    required String artist,
    String art = '',
    int seconds = 0,
    String? artistId,
    String? albumId,
    String? albumTitle,
    bool explicit = false,
    bool isVideo = false,
    String description = '',
    String language = '',
    DateTime? publishedAt,
    DateTime? addedAt,
    DateTime? fetchedAt,
    bool official = false,
    bool madeForKids = false,
  }) {
    final id = videoId.trim();
    final cleanTitle = title.replaceAll(_controls, ' ').trim();
    final cleanArtist = artist.replaceAll(_controls, ' ').trim();
    if (!_youtubeId.hasMatch(id) ||
        cleanTitle.isEmpty ||
        cleanTitle.length > 512)
      return null;
    final sanitizedArt = _sanitizeArt(art);
    return MusicTrack._(
      id: id,
      isYouTube: true,
      title: cleanTitle,
      artist: cleanArtist.isEmpty ? 'YouTube Music' : cleanArtist,
      art: sanitizedArt.isEmpty
          ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg'
          : sanitizedArt,
      seconds: seconds > 0 ? seconds : 0,
      artistId: artistId?.trim().isEmpty == true ? null : artistId?.trim(),
      albumId: albumId?.trim().isEmpty == true ? null : albumId?.trim(),
      albumTitle: albumTitle?.trim().isEmpty == true
          ? null
          : albumTitle?.trim(),
      explicit: explicit,
      isVideo: isVideo,
      description: description,
      language: language,
      publishedAt: publishedAt,
      addedAt: addedAt,
      fetchedAt: fetchedAt ?? DateTime.now().toUtc(),
      official: official,
      madeForKids: madeForKids,
    );
  }

  MusicTrack addedNow() => withAddedAt(DateTime.now().toUtc());
  MusicTrack withAddedAt(DateTime? value) => MusicTrack._(
    id: id,
    isYouTube: isYouTube,
    audio: _audio,
    title: title,
    artist: artist,
    art: art,
    seconds: seconds,
    artistId: artistId,
    albumId: albumId,
    albumTitle: albumTitle,
    explicit: explicit,
    isVideo: isVideo,
    description: description,
    language: language,
    publishedAt: publishedAt,
    fetchedAt: fetchedAt,
    addedAt: value,
    official: official,
    madeForKids: madeForKids,
  );

  static DateTime? _date(Object? value) =>
      value is int && value > 0 && value <= 8640000000000000
      ? DateTime.fromMillisecondsSinceEpoch(value, isUtc: true)
      : null;

  static MusicTrack? fromStorage(Map data) {
    final id = data['id'];
    final title = data['title'];
    final artist = data['artist'];
    if (id is! String ||
        !_storedId.hasMatch(id) ||
        title is! String ||
        title.trim().isEmpty ||
        title.length > 512 ||
        artist is! String ||
        artist.length > 512)
      return null;
    final duration = data['seconds'];
    final seconds = duration is num && duration.isFinite && duration > 0
        ? duration.toInt()
        : 0;
    final added = _date(data['addedAt']);
    if (data['provider'] == 'device' || data['provider'] == 'stream') {
      final raw = data['audioUri'];
      final audio = raw is String ? AudioSource.parse(Uri.tryParse(raw)) : null;
      if (audio == null || audio.provider != data['provider'] || audio.id != id)
        return null;
      return MusicTrack._(
        id: audio.id,
        isYouTube: false,
        audio: audio,
        title: title.replaceAll(_controls, ' ').trim(),
        artist: artist.replaceAll(_controls, ' ').trim(),
        art: audio.artwork(data['art']?.toString() ?? ''),
        seconds: seconds,
        albumTitle: data['albumTitle']?.toString(),
        addedAt: added,
      );
    }
    if (data['provider'] == 'youtube' && _youtubeId.hasMatch(id)) {
      final fetched = _date(data['fetchedAt']);
      // An upgrade from unversioned metadata should schedule a refresh without
      // turning a local favorite into a search query or dropping its identity.
      final expired =
          fetched != null &&
          DateTime.now().toUtc().difference(fetched) >= metadataLifetime;
      return youtube(
        videoId: id,
        title: expired ? id : title,
        artist: expired ? '' : artist,
        art: expired ? '' : data['art']?.toString() ?? '',
        seconds: expired ? 0 : seconds,
        artistId: expired ? null : data['artistId']?.toString(),
        albumId: expired ? null : data['albumId']?.toString(),
        albumTitle: expired ? null : data['albumTitle']?.toString(),
        explicit: data['explicit'] == true,
        isVideo: data['isVideo'] == true,
        language: expired ? '' : data['language']?.toString() ?? '',
        publishedAt: expired ? null : _date(data['publishedAt']),
        addedAt: added,
        fetchedAt:
            fetched ??
            DateTime.now().toUtc().subtract(const Duration(days: 29)),
        official: !expired && data['official'] == true,
        madeForKids: data['madeForKids'] == true,
      );
    }
    // Legacy entries may even have an eleven-character id. Never guess a
    // match from its length, a similar title, an artwork URL or a permalink.
    return MusicTrack._(
      id: id,
      isYouTube: false,
      addedAt: added,
      title: title.replaceAll(_controls, ' ').trim(),
      artist: artist.replaceAll(_controls, ' ').trim(),
      seconds: seconds,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'artist': artist,
    'seconds': seconds,
    'provider': provider,
    if (_audio case final audio?) 'audioUri': audio.uri.toString(),
    if (art.isNotEmpty) 'art': art,
    if (artistId != null) 'artistId': artistId,
    if (albumId != null) 'albumId': albumId,
    if (albumTitle != null) 'albumTitle': albumTitle,
    if (explicit) 'explicit': true,
    if (isVideo) 'isVideo': true,
    if (language.isNotEmpty) 'language': language,
    if (publishedAt != null) 'publishedAt': publishedAt!.millisecondsSinceEpoch,
    if (addedAt != null) 'addedAt': addedAt!.millisecondsSinceEpoch,
    if (fetchedAt != null) 'fetchedAt': fetchedAt!.millisecondsSinceEpoch,
    if (official) 'official': true,
    if (madeForKids) 'madeForKids': true,
  };
}
