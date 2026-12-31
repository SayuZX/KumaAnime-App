import 'package:kumaanime/features/badges/domain/badge_models.dart';

import '../models/seasonal_calendar.dart';

/// Only receipts returned by novaProgression constitute ownership. The local
/// calendar can change display names and availability, never grant a badge.
class BadgeRewardService {
  static const version = 1;
  static const _invalid = FormatException('invalid_seasonal_receipts');

  static List<BadgeEntry> owned(Object? receipts) {
    if (receipts == null) return const [];
    if (receipts is! List || receipts.length > 112) throw _invalid;
    final seen = <String>{};
    final entries = <BadgeEntry>[];
    for (final row in receipts) {
      if (row is! Map) throw _invalid;
      final at = row['at'];
      final event = SeasonalOccasion.fromReceipt(row);
      if (at is! int ||
          at <= 0 ||
          at > 8640000000000000 ||
          !seen.add(event.id)) {
        throw _invalid;
      }
      entries.add(_entry(event, obtainedAt: at));
    }
    return List.unmodifiable(entries);
  }

  static BadgeEntry _entry(
    SeasonalOccasion event, {
    int? obtainedAt,
    bool scheduled = true,
  }) {
    final earned = obtainedAt != null;
    return BadgeEntry(
      id: event.id,
      group: 'event',
      asset: event.asset,
      nameId: event.title,
      nameEn: event.titleEn,
      requirementId:
          'Masuk dan buka Nova saat ${event.title}. Lencana ini menjadi milikmu.',
      requirementEn:
          'Open Nova while signed in on ${event.titleEn}. Once collected, this badge is yours to keep.',
      eventId: scheduled ? event.date : null,
      rarity: event.holiday ? 'legendary' : 'epic',
      source: earned ? 'event' : '',
      seasonal: true,
      limited: true,
      exclusive: true,
      owned: earned,
      obtainedAt: obtainedAt,
      progress: earned ? 1 : 0,
    );
  }

  /// An illustration reused by several occasions occupies just one grid cell.
  /// Keep the entire mobile catalog even if a remote year retires a date.
  static Map<String, BadgeEntry> catalog(
    SeasonalCalendar calendar,
    String today,
  ) {
    final bundled = SeasonalCalendar.bundled;
    final designs = <String, BadgeEntry>{};
    for (final id in bundled.designs) {
      final dates = calendar.forBadge(id);
      final occasion =
          dates.where((e) => e.date.compareTo(today) >= 0).firstOrNull ??
          dates.lastOrNull ??
          bundled.forBadge(id).first;
      designs[id] = _entry(occasion, scheduled: dates.isNotEmpty);
    }
    return Map.unmodifiable(designs);
  }
}
