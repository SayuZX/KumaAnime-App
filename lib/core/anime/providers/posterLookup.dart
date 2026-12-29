import 'dart:async';
import 'dart:convert';

import 'package:kumaanime/core/anime/providers/dohHttpClient.dart';
import 'package:kumaanime/core/app/logging.dart';

class PosterLookup {
  PosterLookup._();

  static final PosterLookup instance = PosterLookup._();

  static const _endpoint = 'https://graphql.anilist.co';
  static const _timeout = Duration(seconds: 14);
  static const _batchSize = 12;
  static const _maxBatchesPerCall = 2;

  final Map<String, String?> _cache = {};

  static String normalize(String title) => title
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)'), ' ')
      .replaceAll(RegExp(r'\b(sub\s*indo|season\s*\d+|tamat|batch|bd)\b'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  String? cached(String title) => _cache[normalize(title)];

  Future<Map<String, String>> covers(List<String> titles) async {
    final wanted = <String>[];
    final seen = <String>{};
    for (final t in titles) {
      final key = normalize(t);
      if (key.length < 3 || !seen.add(key)) continue;
      if (_cache.containsKey(key)) continue;
      wanted.add(t);
    }

    final batches = <List<String>>[];
    for (var i = 0; i < wanted.length; i += _batchSize) {
      batches.add(wanted.skip(i).take(_batchSize).toList());
      if (batches.length >= _maxBatchesPerCall) break;
    }
    for (final batch in batches) {
      await _fetchBatch(batch);
    }

    final out = <String, String>{};
    for (final t in titles) {
      final hit = _cache[normalize(t)];
      if (hit != null && hit.isNotEmpty) out[t] = hit;
    }
    return out;
  }

  Future<void> _fetchBatch(List<String> batch) async {
    final aliases = <String>[];
    final signature = <String>[];
    final variables = <String, dynamic>{};
    for (var i = 0; i < batch.length; i++) {
      aliases.add('a$i: Page(perPage: 1) { media(search: \$s$i, type: ANIME) '
          '{ coverImage { extraLarge large } } }');
      signature.add('\$s$i: String');
      variables['s$i'] = batch[i];
    }
    final query = 'query(${signature.join(', ')}) { ${aliases.join(' ')} }';

    try {
      final res = await DohHttpClient.instance
          .post(
            Uri.parse(_endpoint),
            headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'query': query, 'variables': variables}),
          )
          .timeout(_timeout);
      if (res.statusCode != 200) {
        Logs.app.log('<POSTER> anilist HTTP ${res.statusCode}');
        return;
      }
      final decoded = jsonDecode(res.body);
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! Map) return;

      for (var i = 0; i < batch.length; i++) {
        final key = normalize(batch[i]);
        final page = data['a$i'];
        final media = page is Map ? page['media'] : null;
        String? url;
        if (media is List && media.isNotEmpty) {
          final first = media.first;
          final cover = first is Map ? first['coverImage'] : null;
          if (cover is Map) {
            final candidate = (cover['extraLarge'] ?? cover['large'])?.toString();
            if (candidate != null && candidate.startsWith('http')) url = candidate;
          }
        }
        _cache[key] = url;
      }
    } catch (e) {
      Logs.app.log('<POSTER> anilist lookup failed: $e');
    }
  }
}
