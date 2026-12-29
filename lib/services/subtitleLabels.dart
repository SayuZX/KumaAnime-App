import 'package:kumaanime/models/subtitle.dart';

class SubtitleLabels {
  SubtitleLabels._();

  static const Map<String, String> _languageNames = {
    'indonesian': 'Bahasa Indonesia',
    'indonesia': 'Bahasa Indonesia',
    'bahasa indonesia': 'Bahasa Indonesia',
    'malay': 'Bahasa Melayu',
    'english': 'Bahasa Inggris',
    'japanese': 'Bahasa Jepang',
    'vietnamese': 'Bahasa Vietnam',
    'thai': 'Bahasa Thailand',
    'korean': 'Bahasa Korea',
    'chinese': 'Bahasa Mandarin',
    'chinese bg code': 'Bahasa Mandarin',
    'arabic': 'Bahasa Arab',
    'spanish': 'Bahasa Spanyol',
    'french': 'Bahasa Prancis',
    'german': 'Bahasa Jerman',
    'portuguese': 'Bahasa Portugis',
    'brazilian portuguese': 'Bahasa Portugis (Brasil)',
    'brazillian portuguese': 'Bahasa Portugis (Brasil)',
    'russian': 'Bahasa Rusia',
    'hindi': 'Bahasa Hindi',
    'filipino': 'Bahasa Filipina',
    'tagalog': 'Bahasa Filipina',
    'turkish': 'Bahasa Turki',
    'italian': 'Bahasa Italia',
    'dutch': 'Bahasa Belanda',
    'melayu': 'Bahasa Melayu',
    'inggris': 'Bahasa Inggris',
    'jepang': 'Bahasa Jepang',
    'vietnam': 'Bahasa Vietnam',
    'thailand': 'Bahasa Thailand',
    'korea': 'Bahasa Korea',
    'mandarin': 'Bahasa Mandarin',
    'arab': 'Bahasa Arab',
    'spanyol': 'Bahasa Spanyol',
    'prancis': 'Bahasa Prancis',
    'jerman': 'Bahasa Jerman',
    'portugis': 'Bahasa Portugis',
    'rusia': 'Bahasa Rusia',
    'filipina': 'Bahasa Filipina',
    'turki': 'Bahasa Turki',
    'italia': 'Bahasa Italia',
    'belanda': 'Bahasa Belanda',
    'id': 'Bahasa Indonesia',
    'en': 'Bahasa Inggris',
    'ja': 'Bahasa Jepang',
  };

  static final RegExp _noiseToken = RegExp(
    r'^(?:'
    r'\d{3,4}p|[248]k|\d{4}|'
    r'x26[45]|h\.?26[45]|hevc|avc|av1|'
    r'aac(?:2\.0)?|ddp?(?:5\.1|2\.0)?|eac3|ac3|opus|flac|'
    r'web[-.]?dl|webrip|web|bluray|blu-ray|bdrip|brrip|hdrip|dvdrip|hdtv|remux|'
    r'nf|amzn|dsnp|hulu|atvp|max|iq|viu|'
    r'multi|dual|sub|dub|batch|complete|repack|proper|uncensored|'
    r'hi|sdh|cc|forced|'
    r's\d{1,2}(?:e\d{1,4})?|e(?:p)?\d{1,4}'
    r')$',
    caseSensitive: false,
  );

  static String languageName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;
    final key = trimmed.toLowerCase();
    final mapped = _languageNames[key];
    if (mapped != null) return mapped;
    if (key.startsWith('bahasa ')) {
      return trimmed
          .split(RegExp(r'\s+'))
          .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
          .join(' ');
    }
    return trimmed[0].toUpperCase() + trimmed.substring(1);
  }

  static bool isNoiseToken(String token) {
    final t = token.trim();
    if (t.isEmpty) return true;
    return _noiseToken.hasMatch(t);
  }

  static String? cleanGroupTag(String? raw) {
    final tag = (raw ?? '').trim();
    if (tag.isEmpty || tag.length > 12) return null;
    if (RegExp(r'^\d+$').hasMatch(tag)) return null;
    if (isNoiseToken(tag)) return null;
    return tag;
  }

  static List<String> buildLabels(List<SubtitleTrack> tracks,
      {int episodeNumber = 0}) {
    final byLanguage = <String, int>{};
    for (final t in tracks) {
      final lang = languageName(t.language);
      byLanguage[lang] = (byLanguage[lang] ?? 0) + 1;
    }

    final counters = <String, int>{};
    final labels = <String>[];
    for (final t in tracks) {
      final lang = languageName(t.language);
      var label = lang;
      if ((byLanguage[lang] ?? 0) > 1) {
        final tag = cleanGroupTag(t.note);
        if (tag != null) {
          label = '$lang · $tag';
        } else {
          final n = (counters[lang] ?? 0) + 1;
          counters[lang] = n;
          if (n > 1) label = '$lang $n';
        }
      }
      if (episodeNumber > 0 && t.episode != null && t.episode! > 0) {
        label = '$label · Ep ${t.episode}';
      }
      labels.add(label);
    }
    return labels;
  }
}
