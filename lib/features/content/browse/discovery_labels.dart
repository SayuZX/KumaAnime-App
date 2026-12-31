import 'package:kumaanime/l10n/generated/app_localizations.dart';

extension DiscoveryLabels on AppLocalizations {
  bool get _id => localeName == 'id';
  String get dramaTitle => _id ? 'Drama Asia' : 'Asian drama';
  String get comicTitle => _id ? 'Manga & komik' : 'Manga & comics';
  String get readHere => _id ? 'Baca di Nova' : 'Read on Nova';
  String get watchHere => _id ? 'Tonton di Nova' : 'Watch on Nova';
  String get silentFilm => _id ? 'Film bisu' : 'Silent film';
  String get minimumRating => _id ? 'Rating minimum' : 'Minimum rating';
  String get indonesianEditions => _id ? 'Baca dalam bahasa Indonesia' : 'Read in Indonesian';
  String openDistributor(String host) => _id ? 'Buka di $host' : 'Open on $host';

  String dramaCategory(String key) => switch (key) {
    'KR' => _id ? 'Drama Korea' : 'Korean drama',
    'CN' => _id ? 'Drama Tiongkok' : 'Chinese drama',
    'JP' => _id ? 'Drama Jepang' : 'Japanese drama',
    'TH' => _id ? 'Drama Thailand' : 'Thai drama',
    'ID' => _id ? 'Drama Indonesia' : 'Indonesian drama',
    'TW' => _id ? 'Drama Taiwan' : 'Taiwanese drama',
    'short-drama' => _id ? 'Drama pendek' : 'Short drama',
    'variety-show' => _id ? 'Acara varietas' : 'Variety shows',
    'ongoing' => cbOngoing,
    'upcoming' => cbUpcoming,
    'completed' => cbCompleted,
    'schedule' => cbSchedule,
    'asian-drama' => cbAll,
    _ => key,
  };

  String comicCategory(String key) => switch (key) {
    'manga' => _id ? 'Manga Jepang' : 'Japanese manga',
    'manhwa' => _id ? 'Manhwa Korea' : 'Korean manhwa',
    'manhua' => _id ? 'Manhua Tiongkok' : 'Chinese manhua',
    'ID' => _id ? 'Komik Indonesia' : 'Indonesian comics',
    'indonesian' => indonesianEditions,
    'comic' => cbComics,
    _ => key,
  };
}
