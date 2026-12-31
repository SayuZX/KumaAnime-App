import 'dart:math' as math;

import '../browse/catalog.dart' show unitOrdinal;
import '../content.dart';
import '../playback/policy.dart' show mediaUri, protectedMedia;

enum ReadingMode {
  vertical,
  horizontal,
  continuous,
  webtoon,
  spread;

  bool get paged => this == horizontal || this == spread || this == vertical;
  bool get horizontalAxis => this == horizontal || this == spread;
  int get step => this == spread ? 2 : 1;
}

enum ReaderPaper { theme, black, white, warm }

enum ReaderLock { system, portrait, landscape }

enum ReaderQuality { economical, automatic, high }

class ReaderSettings {
  ReaderSettings(ContentKind kind, Object? saved) {
    final data = saved is Map ? saved : const {};
    final strip = kind == ContentKind.manhwa || kind == ContentKind.manhua;
    mode =
        ReadingMode.values.asNameMap()[data['mode']] ??
        (strip ? ReadingMode.webtoon : ReadingMode.horizontal);
    rtl = data['rtl'] == null ? kind == ContentKind.manga : data['rtl'] == true;
    paper = ReaderPaper.values.asNameMap()[data['paper']] ?? ReaderPaper.theme;
    lock = ReaderLock.values.asNameMap()[data['lock']] ?? ReaderLock.system;
    quality =
        ReaderQuality.values.asNameMap()[data['quality']] ??
        ReaderQuality.automatic;
    autoNext = data['auto'] != false;
    night = data['night'] == true;
    crop = data['crop'] == true;
    awake = data['awake'] != false;
    volume = data['volume'] == true;
    final gap = data['spacing'];
    spacing = gap is num && gap.isFinite ? gap.toDouble().clamp(0, 24) : 8;
  }

  late ReadingMode mode;
  late ReaderPaper paper;
  late ReaderLock lock;
  late ReaderQuality quality;
  late bool rtl, autoNext, night, crop, awake, volume;
  late double spacing;
  double get gap => mode == ReadingMode.webtoon ? 0 : spacing;
  bool get reverse => rtl && mode.horizontalAxis;

  Map<String, Object> serialize() => {
    'mode': mode.name,
    'rtl': rtl,
    'paper': paper.name,
    'lock': lock.name,
    'quality': quality.name,
    'auto': autoNext,
    'night': night,
    'crop': crop,
    'awake': awake,
    'volume': volume,
    'spacing': spacing,
  };
}

/// Keep chapter identity stable, including specials and ties (e.g. 4 and 4.5).
List<ContentUnit> orderedChapters(Iterable<ContentUnit> source) {
  final unique = {for (final u in source) u.id: u};
  final chapters = unique.values.toList();
  if (chapters.every((u) => unitOrdinal(u) > 0)) {
    final order = {for (final (i, u) in chapters.indexed) u.id: i};
    chapters.sort((a, b) {
      final season = a.seasonOrder.compareTo(b.seasonOrder);
      if (season != 0) return season;
      final number = unitOrdinal(a).compareTo(unitOrdinal(b));
      return number != 0 ? number : order[a.id]!.compareTo(order[b.id]!);
    });
  }
  return chapters;
}

DateTime? chapterDeadline(ContentUnit unit, {required bool local}) {
  final deadlines = <DateTime>[];
  for (final field in ['expiresAt', if (local) 'offlineExpiresAt']) {
    if (unit.data[field] == null) continue;
    final date = unit.date(field);
    if (date == null) throw const ContentFailure('expired');
    deadlines.add(date);
  }
  if (deadlines.isEmpty) return null;
  return deadlines.reduce((a, b) => a.isBefore(b) ? a : b);
}

void validateChapter(
  ContentUnit unit, {
  required String id,
  required bool local,
  required DateTime now,
}) {
  if (unit.id != id ||
      unit.pages.isEmpty ||
      unit.pages.length != (unit.data['pages'] as List).length ||
      (unit.integer('pageCount') > 0 &&
          unit.integer('pageCount') != unit.pages.length) ||
      protectedMedia(unit.data) ||
      (unit.data['release'] != null && unit.release?.isAfter(now) != false) ||
      unit.license.isEmpty ||
      (local && !unit.downloadable)) {
    throw const ContentFailure('rights');
  }
  if (chapterDeadline(unit, local: local)?.isAfter(now) == false)
    throw const ContentFailure('expired');
  final captions = unit.data['pageCaptions'];
  if (captions != null &&
      (captions is! List ||
          captions.length != unit.pages.length ||
          captions.any((value) => value is! String || value.runes.length > 2000))) {
    throw const ContentFailure('invalid_page');
  }
  if (unit.pages.any((page) => mediaUri(page, offline: local) == null))
    throw const ContentFailure('invalid_page');
}

/// An anchor is the fraction above the top edge, not a device pixel offset.
/// Never revive a local offset for a different (newer, synchronized) page.
double savedFraction(Object? value, int page) {
  if (value is! Map || value['page'] != page) return 0;
  final y = value['fraction'];
  return y is num && y.isFinite ? y.toDouble().clamp(0, 1) : 0;
}

class StripLayout {
  StripLayout(int count, double estimate)
    : starts = List.generate(count + 1, (i) => i * estimate);
  final List<double> starts;
  double get height => starts.last;
  double extent(int index) => starts[index + 1] - starts[index];

  int pageAt(double y) {
    var left = 0, right = starts.length - 1;
    while (right - left > 1) {
      final mid = (left + right) ~/ 2;
      if (starts[mid] <= y) {
        left = mid;
      } else {
        right = mid;
      }
    }
    return left;
  }

  /// When a prefetched image above the reader changes height, preserve the
  /// current text line instead of jumping by the newly measured difference.
  double measure(int index, double actual, double scroll) {
    final delta = actual - extent(index);
    if (delta.abs() < .01) return scroll;
    final above = starts[index + 1] <= scroll;
    for (var i = index + 1; i < starts.length; i++) {
      starts[i] += delta;
    }
    return above ? scroll + delta : scroll;
  }
}

/// Pixel budget applies per visible strip, never to a whole chapter.
class ReaderBudget {
  const ReaderBudget({required this.low, required this.quality});
  final bool low;
  final ReaderQuality quality;
  bool get compact => low || quality == ReaderQuality.economical;
  int get pixels => compact
      ? 524288
      : quality == ReaderQuality.high
      ? 2097152
      : 1310720;
  int width(double displayPixels) =>
      (displayPixels *
              (compact
                  ? .8
                  : quality == ReaderQuality.high
                  ? 1.5
                  : 1))
          .ceil()
          .clamp(1, compact ? 1024 : 2048);
  double get buffer => compact ? .12 : .65;
  int tileHeight(int sourceWidth, int targetWidth) =>
      math.max(1, (pixels * sourceWidth / (targetWidth * targetWidth)).floor());
}
