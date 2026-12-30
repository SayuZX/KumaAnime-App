import 'dart:async';

import 'package:kumaanime/core/music/providers/music_http_client.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

String musicErrorMessage(AppLocalizations loc, Object? error) {
  if (error is MusicRateLimitException) {
    return loc.musicSlowDown;
  }
  if (error is TimeoutException) {
    return loc.musicLoadTimedOut;
  }
  if (error is! YouTubeApiException) return loc.musicListError;
  return switch (error.kind) {
    YouTubeApiErrorKind.notConfigured => loc.musicNoProviderKey,
    YouTubeApiErrorKind.apiDisabled => loc.musicProviderDisabled,
    YouTubeApiErrorKind.identityUnavailable => loc.musicUnverifiedInstall,
    YouTubeApiErrorKind.invalidKey ||
    YouTubeApiErrorKind.restricted => loc.musicCheckForUpdate,
    YouTubeApiErrorKind.accessDenied => loc.musicAccessDenied,
    YouTubeApiErrorKind.authenticationRequired => loc.musicCatalogConnect,
    YouTubeApiErrorKind.regionalRestriction => loc.musicCatalogRegion,
    YouTubeApiErrorKind.quotaExceeded => loc.musicApiQuota,
    YouTubeApiErrorKind.rateLimited => loc.musicTryLater,
    YouTubeApiErrorKind.timeout => loc.musicApiTimeout,
    YouTubeApiErrorKind.notFound => loc.musicApiUnavailable,
    YouTubeApiErrorKind.network => loc.musicListError,
    YouTubeApiErrorKind.invalidRequest => loc.musicCatalogRequest,
    YouTubeApiErrorKind.invalidResponse => loc.musicCatalogResponse,
    YouTubeApiErrorKind.unavailable => loc.musicCatalogTemporary,
  };
}
