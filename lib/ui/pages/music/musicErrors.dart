import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

String musicErrorMessage(AppLocalizations loc, Object? error) {
  if (error is! YouTubeApiException) return loc.musicListError;
  final id = loc.localeName.startsWith('id');
  return switch (error.kind) {
    YouTubeApiErrorKind.notConfigured => loc.musicApiSetup,
    YouTubeApiErrorKind.invalidKey =>
      id
          ? 'Kunci YouTube Data API tidak valid.'
          : 'Invalid YouTube Data API key.',
    YouTubeApiErrorKind.restricted =>
      id
          ? 'Akses YouTube ditolak untuk aplikasi ini. Periksa batasan kunci API.'
          : 'YouTube denied access to this app. Check the API key restrictions.',
    YouTubeApiErrorKind.apiDisabled =>
      id
          ? 'YouTube Data API v3 belum aktif untuk proyek ini.'
          : 'YouTube Data API v3 is not enabled for this project.',
    YouTubeApiErrorKind.quotaExceeded ||
    YouTubeApiErrorKind.rateLimited => loc.musicApiQuota,
    YouTubeApiErrorKind.timeout => loc.musicApiTimeout,
    YouTubeApiErrorKind.notFound => loc.musicApiUnavailable,
    _ => loc.musicListError,
  };
}
