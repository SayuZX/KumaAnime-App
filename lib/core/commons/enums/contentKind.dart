enum ContentKind { anime, movie, music, unknown }

ContentKind deriveContentKind({
  String? databaseType,
  String? databaseFormat,
  List<String>? genres,
  bool? isMovie,
  int? totalEpisodes,
}) {
  if (isMovie == true) return ContentKind.movie;

  final format = databaseFormat?.toUpperCase() ?? '';
  if (format.contains('MOVIE')) return ContentKind.movie;
  if (format.contains('MUSIC')) return ContentKind.music;

  final type = databaseType?.toUpperCase() ?? '';
  if (type.contains('MOVIE')) return ContentKind.movie;
  if (type.contains('MUSIC')) return ContentKind.music;
  if (genres != null && genres.any((g) => g.toLowerCase() == 'music')) {
    return ContentKind.music;
  }
  return ContentKind.anime;
}
