class TitleNormalizer {
  TitleNormalizer._();

  static final _bracketed = RegExp(r'[\[【\(].*?[\]】\)]');
  static final _resolution =
      RegExp(r'\b(2160p|1440p|1080p|720p|480p|360p|4k|8k)\b', caseSensitive: false);
  static final _episode = RegExp(
      r'([-~_.\s]+(episode|ep|e)\s*\d{1,4}|\s+-\s*\d{1,4})\s*$',
      caseSensitive: false);
  static final _season = RegExp(
      r'\b(\d{1,2}(st|nd|rd|th)\s+season|season\s*\d{1,2}|s\d{1,2}|part\s*\d{1,2})\b\s*$',
      caseSensitive: false);
  static final _typeSuffix = RegExp(
      r'\b(tv|movie|ova|ona|special|specials)\b\s*$',
      caseSensitive: false);
  static final _separators = RegExp(r'[_.]+');
  static final _punctuation = RegExp(r'[!?,;:]+');
  static final _multiSpace = RegExp(r'\s+');
  static final _edgePunct = RegExp(r'^[\s\-:~,]+|[\s\-:~,]+$');

  static int? extractSeason(String raw) {
    final sMatch = RegExp(
      r'\b(?:season\s*(\d{1,2})|s(\d{1,2})|(\d{1,2})(?:st|nd|rd|th)\s+season|part\s*(\d{1,2}))\b',
      caseSensitive: false,
    ).firstMatch(raw);
    if (sMatch != null) {
      return int.tryParse(sMatch.group(1) ??
          sMatch.group(2) ??
          sMatch.group(3) ??
          sMatch.group(4) ??
          '');
    }
    return null;
  }

  static bool isMovie(String raw) {
    return RegExp(r'\b(movie|the movie|gekijouban)\b', caseSensitive: false)
        .hasMatch(raw);
  }

  static String normalize(String raw, {bool stripSeason = false}) {
    var s = raw;
    s = s.replaceAll(_bracketed, ' ');
    s = s.replaceAll(_resolution, ' ');
    s = s.replaceAll(_separators, ' ');
    s = s.replaceAll(_punctuation, ' ');
    String prev;
    do {
      prev = s;
      s = s.replaceAll(_edgePunct, '');
      s = s.replaceFirst(_episode, '');
      if (stripSeason) {
        s = s.replaceFirst(_season, '');
        s = s.replaceFirst(_typeSuffix, '');
      }
    } while (s != prev);
    s = s.replaceAll(_multiSpace, ' ');
    return s.replaceAll(_edgePunct, '').trim();
  }

  static double similarity(String a, String b) {
    final seasonA = extractSeason(a);
    final seasonB = extractSeason(b);

    // Mismatched explicit seasons must never match
    if (seasonA != null && seasonB != null && seasonA != seasonB) {
      return 0.0;
    }

    final movieA = isMovie(a);
    final movieB = isMovie(b);
    if (movieA != movieB) {
      // Movie vs Series mismatch penalty
      return 0.2;
    }

    // Season 2+ should not match unversioned root season 1
    if ((seasonA != null && seasonA > 1 && seasonB == null) ||
        (seasonB != null && seasonB > 1 && seasonA == null)) {
      final baseA = normalize(a, stripSeason: true).toLowerCase();
      final baseB = normalize(b, stripSeason: true).toLowerCase();
      if (baseA == baseB) return 0.4;
    }

    final na = normalize(a, stripSeason: false).toLowerCase();
    final nb = normalize(b, stripSeason: false).toLowerCase();
    if (na.isEmpty || nb.isEmpty) return na == nb ? 1.0 : 0.0;
    if (na == nb) return 1.0;

    final ba = _bigrams(na);
    final bb = _bigrams(nb);
    if (ba.isEmpty || bb.isEmpty) return na == nb ? 1.0 : 0.0;

    int intersection = 0;
    final counts = <String, int>{};
    for (final g in ba) {
      counts[g] = (counts[g] ?? 0) + 1;
    }
    for (final g in bb) {
      final c = counts[g] ?? 0;
      if (c > 0) {
        intersection++;
        counts[g] = c - 1;
      }
    }
    return (2.0 * intersection) / (ba.length + bb.length);
  }

  static List<String> _bigrams(String s) {
    final runes = s.runes.toList();
    if (runes.length < 2) return [s];
    final grams = <String>[];
    for (var i = 0; i < runes.length - 1; i++) {
      grams.add(String.fromCharCodes([runes[i], runes[i + 1]]));
    }
    return grams;
  }

  static List<String> candidateTitles({
    Map<String, String?>? title,
    List<String?>? synonyms,
    String? fallback,
  }) {
    final out = <String>[];
    final seen = <String>{};
    void add(String? t) {
      if (t == null) return;
      final n = normalize(t, stripSeason: false);
      if (n.isEmpty) return;
      if (seen.add(n.toLowerCase())) out.add(n);
    }

    add(title?['romaji']);
    add(title?['english']);
    add(title?['native']);
    (synonyms ?? const []).forEach(add);
    add(fallback);
    return out;
  }
}
