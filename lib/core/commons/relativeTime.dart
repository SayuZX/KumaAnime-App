import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// Compact localized relative timestamp shared by the watch social sheet and
/// the request comment thread ("just now", "5m", "3h", "2d", "1w").
String relativeTimeLabel(AppLocalizations loc, DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inSeconds < 60) return loc.wssJustNow;
  if (diff.inMinutes < 60) return loc.wssMinutesShort(diff.inMinutes);
  if (diff.inHours < 24) return loc.wssHoursShort(diff.inHours);
  if (diff.inDays < 7) return loc.wssDaysShort(diff.inDays);
  return loc.wssWeeksShort((diff.inDays / 7).floor());
}
