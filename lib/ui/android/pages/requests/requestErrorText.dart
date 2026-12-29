import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

String requestErrorText(AppLocalizations loc, RequestError error) =>
    switch (error) {
      RequestError.title => loc.reqErrTitle,
      RequestError.reason => loc.reqErrReason,
      RequestError.episodes => loc.reqErrEpisodes,
      RequestError.duration => loc.reqErrDuration,
      RequestError.year => loc.reqErrYear,
      RequestError.unavailable => loc.reqUnavailable,
      RequestError.sendFailed => loc.reqSubmitFailed,
    };
