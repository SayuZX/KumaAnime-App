typedef ContentData = Map<String, dynamic>;

enum ContentKind {
  movie,
  series,
  anime,
  donghua,
  manga,
  manhwa,
  manhua,
  comic,
  novel;

  bool get readable => switch (this) {
    manga || manhwa || manhua || comic || novel => true,
    _ => false,
  };
}

enum ProviderStatus {
  online,
  degraded,
  offline,
  maintenance,
  rateLimited,
  disabled,
}

class ContentFailure implements Exception {
  const ContentFailure(this.code);
  final String code;
  @override
  String toString() => 'ContentFailure($code)';
}

abstract base class _Entity {
  _Entity(this.data);
  final ContentData data;
  String text(String key) => data[key]?.toString().trim() ?? '';
  int integer(String key) => switch (data[key]) {
    num n => n.toInt(),
    String s => int.tryParse(s) ?? 0,
    _ => 0,
  };
  List<String> strings(String key) => data[key] is List
      ? (data[key] as List)
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .toList(growable: false)
      : const [];
  List<ContentData> rows(String key) => data[key] is List
      ? [
          for (final value in data[key] as List)
            if (value is ContentData)
              value
            else if (value is Map)
              Map<String, dynamic>.from(value),
        ]
      : const [];
  DateTime? date(String key) => switch (data[key]) {
    int ms when ms > 0 && ms <= 8640000000000000 =>
      DateTime.fromMillisecondsSinceEpoch(ms),
    String value => DateTime.tryParse(value),
    _ => null,
  };
  String get id => text('id');
  String get provider => text('provider');
  String get url => text('url');
  String get license => text('license');
  String get language => text('language');
  bool get downloadable => data['downloadable'] == true;
  DateTime? get expiresAt => date('expiresAt');
  DateTime? get offlineExpiresAt => date('offlineExpiresAt');
  int get bytes => integer('bytes');
}

abstract base class _Playable extends _Entity {
  _Playable(super.data);
  String get title => text('title');
  String get synopsis => text('synopsis');
  int get duration => integer('duration');
  late final List<ContentSource> sources = rows('sources')
      .map(ContentSource.fromMap)
      .toList(growable: false);
}

final class ContentSource extends _Entity {
  ContentSource.fromMap(super.data);
  String get label => text('label');
  String get format => text('format');
  bool get background => data['background'] == true;
  int get height => integer('height');
  bool get expired => expiresAt?.isAfter(DateTime.now()) == false;
  late final List<ContentData> subtitles = rows('subtitles');
}

final class ContentUnit extends _Playable {
  ContentUnit.fromMap(super.data);
  int get season => integer('season');
  // Missing season is the first run; explicit season zero denotes specials.
  int get seasonOrder => data['season'] == null ? 1 : season;
  int get number => integer('number');
  String get thumbnail => text('thumbnail');
  bool get filler => data['filler'] == true;
  DateTime? get release => date('release')?.toLocal();
  late final List<String> pages = strings('pages');
}

final class ContentItem extends _Playable {
  ContentItem.fromMap(super.data);
  late final ContentKind kind = ContentKind.values.firstWhere(
    (k) => k.name == text('kind'),
    orElse: () => throw const ContentFailure('invalid_kind'),
  );
  bool get readable => kind.readable;
  // ISO 639 zxx alone can also mean instrumental music or ambient sound.
  bool get silentEdition => !readable && language.toLowerCase() == 'silent';
  String get originalTitle => text('originalTitle');
  String get poster => text('poster');
  String get banner => text('banner');
  String get trailer => text('trailer');
  String get country => text('country');
  String get status => text('status');
  int get year => integer('year');
  int get episodeCount => integer('episodeCount');
  int get chapterCount => integer('chapterCount');
  double get rating => double.tryParse(text('rating')) ?? 0;
  late final List<String> genres = strings('genres');
  late final List<String> aliases = strings('aliases');
  late final List<String> studios = strings('studios');
  late final List<String> authors = strings('authors');
  late final List<String> artists = strings('artists');
  late final List<String> cast = strings('cast');
  late final List<String> characters = strings('characters');
  late final List<String> subtitleLanguages = strings('subtitleLanguages');
  late final List<ContentUnit> units = rows('units')
      .map(ContentUnit.fromMap)
      .toList(growable: false);
  late final List<ContentItem> related = rows('related')
      .map(ContentItem.fromMap)
      .toList(growable: false);
}

final class ContentPage {
  const ContentPage({
    required this.items,
    required this.more,
    this.unavailable = const [],
    this.stale = false,
  });
  final List<ContentItem> items;
  final List<String> unavailable;
  final bool more, stale;
}

final class ContentUnits {
  const ContentUnits({required this.items, required this.more});
  final List<ContentUnit> items;
  final bool more;
}
