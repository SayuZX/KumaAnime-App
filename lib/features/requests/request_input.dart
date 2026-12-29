import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_metadata.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum RequestInput {
  title(RequestLimits.shortText),
  altTitle(RequestLimits.shortText),
  creator(RequestLimits.shortText),
  count(5),
  year(4),
  genre(RequestLimits.shortText),
  poster(RequestLimits.url),
  synopsis(RequestLimits.synopsis),
  reason(RequestLimits.reason),
  notes(RequestLimits.notes);

  const RequestInput(this.limit);
  final int limit;

  bool get metadata => this != title && this != reason && this != notes;
  bool get numeric => this == year || this == count;
  bool get multiline => this == reason || this == notes || this == synopsis;

  String label(RequestCategory category, AppLocalizations loc) {
    final id = loc.localeName.startsWith('id');
    return switch (this) {
      title => loc.reqFieldTitle,
      altTitle =>
        category == RequestCategory.anime
            ? loc.reqFieldAltTitleAnime
            : loc.reqFieldAltTitleFilm,
      creator => switch (category) {
        RequestCategory.anime => loc.reqFieldCreatorAnime,
        RequestCategory.film => loc.reqFieldCreatorFilm,
        RequestCategory.series => id ? 'Kreator' : 'Creator',
        RequestCategory.music => id ? 'Artis' : 'Artist',
        RequestCategory.donghua => loc.reqFieldCreatorAnime,
        _ => loc.caAuthor,
      },
      count => switch (category) {
        RequestCategory.music => id ? 'Durasi (detik)' : 'Duration (seconds)',
        RequestCategory.film => loc.reqFieldCountFilm,
        _ when category.readable => loc.caChapters,
        _ => loc.reqFieldCountAnime,
      },
      year => loc.reqFieldYear,
      genre => loc.reqFieldGenre,
      poster => id ? 'Tautan poster' : 'Poster URL',
      synopsis => loc.imSynopsis,
      reason =>
        category == RequestCategory.anime ? loc.reqFieldReason : loc.reqStepWhy,
      notes => '${id ? 'Catatan' : 'Notes'} · ${loc.reqOptional}',
    };
  }

  String? hint(RequestCategory category, AppLocalizations loc) {
    final id = loc.localeName.startsWith('id');
    return switch (this) {
      title => loc.reqSearchPlaceholder,
      reason when category == RequestCategory.anime => loc.reqFieldReasonHint,
      reason =>
        id
            ? 'Mengapa kamu merekomendasikannya?'
            : 'What makes it worth adding?',
      notes =>
        id
            ? 'Versi, bahasa, atau detail lain'
            : 'Version, language or other details',
      genre when category != RequestCategory.music => loc.reqFieldGenreHint,
      poster => 'https://',
      _ => null,
    };
  }

  String value(ContentRequest request) => switch (this) {
    title => request.title,
    altTitle => request.altTitle,
    creator => request.creator,
    count => request.count == 0 ? '' : request.count.toString(),
    year => request.year == 0 ? '' : request.year.toString(),
    genre => request.genre,
    poster => request.poster,
    synopsis => request.synopsis,
    reason => request.reason,
    notes => request.notes,
  };

  static final _titleText = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _digits = RegExp(r'^\d+$');
  static final _titleBreaks = RegExp(r'[\r\n\t]');
  static final _invalid = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');

  String? validate(
    String text,
    RequestCategory category,
    AppLocalizations loc,
  ) {
    final value = text.trim();
    final id = loc.localeName.startsWith('id');
    if (_invalid.hasMatch(value)) {
      return id ? 'Karakter tidak valid' : 'Invalid characters';
    }
    if (this == title) {
      if (!RequestLimits.validTitleLength(value)) return loc.reqErrTitle;
      if (!_titleText.hasMatch(value) || _titleBreaks.hasMatch(value)) {
        return id
            ? 'Masukkan judul dengan huruf atau angka'
            : 'Include a letter or number in the title';
      }
    }
    if (this == reason && !RequestLimits.validReasonLength(value)) {
      return loc.reqErrReason;
    }
    if (value.isEmpty) return null;
    if (this == poster && requestHttpsUri(value) == null) {
      return id ? 'Gunakan tautan HTTPS yang valid' : 'Enter a valid HTTPS URL';
    }
    if (numeric) {
      final n = _digits.hasMatch(value) ? int.tryParse(value) : null;
      if (this == year && !RequestLimits.validYear(n, category: category))
        return loc.reqErrYear;
      if (this == count && !RequestLimits.validCount(n)) {
        if (category.readable) return loc.caChapterError;
        return category.episodic ? loc.reqErrEpisodes : loc.reqErrDuration;
      }
    }
    if (value.length > limit) {
      return id ? 'Maksimal $limit karakter' : 'Use up to $limit characters';
    }
    return null;
  }
}
