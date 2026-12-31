import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';

import '../models/content.dart';
import '../playback/bundled_captions.dart' show hasIndonesianCaptions;

class ContentRepository {
  ContentRepository({http.Client? client}) : _client = client ?? http.Client();
  static final instance = ContentRepository();
  final http.Client _client;
  final _cache =
      LinkedHashMap<String, ({DateTime until, ContentData result})>();
  final _loading = <String, Future<ContentData>>{};
  final _versions = <String, Object>{};
  static const _deadline = Duration(seconds: 24);
  static const _maxPayload = 4 * 1024 * 1024;
  static const _maxEntries = 72;
  String get _locale => currentUserSettings?.locale == 'id' ? 'id' : 'en';
  void _invalidate() {
    _cache.clear();
    _versions.clear();
    _loading.clear();
  }

  void close() {
    _client.close();
    _invalidate();
  }

  Future<ContentData> _post(String body, Future<void>? abortTrigger) async {
    final cancel = Completer<void>();
    final timer = Timer(_deadline, () {
      if (!cancel.isCompleted) cancel.complete();
    });
    final signal = abortTrigger == null
        ? cancel.future
        : Future.any([cancel.future, abortTrigger]);
    try {
      final request =
          http.AbortableRequest(
              'POST',
              novaMemberEndpoint('catalog'),
              abortTrigger: signal,
            )
            ..headers[HttpHeaders.contentTypeHeader] = 'application/json'
            ..followRedirects = false
            ..bodyBytes = utf8.encode(body);
      final response = await _client.send(request);
      final output = BytesBuilder(copy: false);
      await for (final bytes in response.stream) {
        if (output.length + bytes.length > _maxPayload)
          throw const ContentFailure('too_large');
        output.add(bytes);
      }
      final data = novaMemberResponse(
        http.Response.bytes(output.takeBytes(), response.statusCode),
      );
      return data;
    } on NovaMemberException catch (e) {
      throw ContentFailure(e.code);
    } on http.RequestAbortedException {
      throw ContentFailure(
        cancel.isCompleted ? 'deadline-exceeded' : 'cancelled',
      );
    } on http.ClientException {
      throw const ContentFailure('unavailable');
    } on IOException {
      throw const ContentFailure('unavailable');
    } finally {
      timer.cancel();
    }
  }

  Future<ContentData> _read(
    ContentData input, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) {
    final request = {...input, 'locale': _locale};
    final key = jsonEncode(request);
    final hit = _cache.remove(key);
    if (!refresh && hit != null && hit.until.isAfter(DateTime.now())) {
      _cache[key] = hit;
      return Future.value(hit.result);
    }
    final single = abortTrigger == null && !refresh;
    if (single && _loading.containsKey(key)) return _loading[key]!;
    final version = _versions[key] = Object();
    if (refresh) _loading.remove(key);
    final future =
        _post(
              refresh ? jsonEncode({...request, 'refresh': true}) : key,
              abortTrigger,
            )
            .then((data) {
              final payload = data['result'];
              if (payload is! ContentData)
                throw const ContentFailure('invalid_response');
              final ttl = data['ttlSeconds'];
              if (identical(_versions[key], version) &&
                  ttl is int &&
                  ttl > 0 &&
                  input['action'] != 'resolve') {
                if (_cache.length >= _maxEntries)
                  _cache.remove(_cache.keys.first);
                _cache[key] = (
                  until: DateTime.now().add(
                    Duration(seconds: ttl.clamp(1, 180)),
                  ),
                  result: payload,
                );
              }
              return payload;
            })
            .whenComplete(() {
              if (identical(_versions[key], version)) _versions.remove(key);
            });
    if (!single) return future;
    late final Future<ContentData> shared;
    shared = future.whenComplete(() {
      if (identical(_loading[key], shared)) _loading.remove(key);
    });
    return _loading[key] = shared;
  }

  static Iterable<ContentData> _rows(ContentData response) {
    if (response['items'] is! List)
      throw const ContentFailure('invalid_response');
    return (response['items'] as List).whereType<ContentData>();
  }

  Future<ContentPage> search({
    String query = '',
    String kind = 'all',
    String sort = 'popular',
    int page = 1,
    ContentData filters = const {},
    Future<void>? abortTrigger,
    bool refresh = false,
  }) async {
    // Filtering a cached page locally also works with older gateways that
    // don't yet accept numeric ratings or know about packaged subtitles.
    final minimum = filters['minRating'];
    if (minimum != null &&
        (minimum is! num || !minimum.isFinite || minimum < 0 || minimum > 10)) {
      throw const ContentFailure('invalid-argument');
    }
    final indonesian = kind == 'indonesian';
    final localSubtitles = kind == 'series' && filters['sub'] == 'id';
    final wire = {...filters}..remove('minRating');
    if (localSubtitles) wire.remove('sub');
    if (indonesian) {
      wire['language'] = 'id';
      wire['playable'] = true;
    }
    final trending = sort == 'trending' && filters['collection'] == 'asian-drama';
    final data = await _read(
      {
        'action': 'search',
        'kind': indonesian ? 'all' : kind,
        'query': query.trim(),
        // Use dated broadcasts, not an undated popularity index, on older gateways.
        'sort': trending ? 'latest' : sort,
        'page': page,
        'filters': wire,
      },
      abortTrigger: abortTrigger,
      refresh: refresh,
    );
    final items = <ContentItem>[];
    for (final row in _rows(data)) {
      if (trending && row['previousEpisode'] is! Map) continue;
      if (indonesian && !const {'comic', 'manga', 'manhwa', 'manhua'}.contains(row['kind'])) continue;
      final rating = row['rating'];
      if (minimum is num && (rating is! num || !rating.isFinite || rating < minimum)) continue;
      final item = _item(row);
      if (localSubtitles && !item.subtitleLanguages.any((s) =>
          const {'id', 'ind', 'indonesian', 'bahasa indonesia'}.contains(s.toLowerCase().split(RegExp('[-_]')).first))) continue;
      items.add(item);
    }
    if (trending) {
      items.sort((a, b) {
        final byWeight = b.integer('popularity').compareTo(a.integer('popularity'));
        if (byWeight != 0) return byWeight;
        String release(ContentItem i) => i.data['previousEpisode']['release']?.toString() ?? '';
        return release(b).compareTo(release(a));
      });
    }
    return ContentPage(
      items: items,
      more: data['more'] == true,
      stale: data['stale'] == true,
      unavailable: (data['unavailable'] as List? ?? const [])
          .whereType<String>()
          .toList(growable: false),
    );
  }

  static ContentItem _item(ContentData data) {
    final item = ContentItem.fromMap(data);
    if (item.data['playable'] != true || !hasIndonesianCaptions(item.id) ||
        item.subtitleLanguages.contains('id')) return item;
    return ContentItem.fromMap({
      ...data,
      'subtitleLanguages': [...item.subtitleLanguages, 'id'],
    });
  }

  Future<ContentItem> detail(
    String id, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async => _item(
    await _read(
      {'action': 'detail', 'id': id},
      refresh: refresh,
      abortTrigger: abortTrigger,
    ),
  );
  Future<ContentUnits> units(
    String id, {
    int page = 1,
    int? season,
    Future<void>? abortTrigger,
  }) async {
    final data = await _read({
      'action': 'units',
      'id': id,
      'page': page,
      'season': ?season,
    }, abortTrigger: abortTrigger);
    return ContentUnits(
      items: _rows(data).map(ContentUnit.fromMap).toList(growable: false),
      more: data['more'] == true,
    );
  }

  Future<ContentUnit> resolve(
    String id,
    String unitId, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async => ContentUnit.fromMap(
    await _read(
      {'action': 'resolve', 'id': id, 'unitId': unitId},
      refresh: refresh,
      abortTrigger: abortTrigger,
    ),
  );
  Future<ContentData> command(
    String action, [
    ContentData data = const {},
  ]) async {
    if (!FirebaseBootstrap.initialized)
      throw const ContentFailure('unauthenticated');
    final user = FirebaseAuth.instance.currentUser;
    if (user == null ||
        user.isAnonymous ||
        data['account'] != null && data['account'] != user.uid)
      throw const ContentFailure('unauthenticated');
    try {
      final response = await novaMemberCall('novaContent', _deadline, {
        ...data,
        'action': action,
        'owner': user.uid,
        'locale': _locale,
      });
      if (action.startsWith('admin.') &&
          action != 'admin.providers' &&
          action != 'admin.access')
        _invalidate();
      return response;
    } on NovaMemberException catch (e) {
      throw ContentFailure(e.code);
    }
  }
}
