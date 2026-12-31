import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart' show SubtitleFormat;
import 'package:kumaanime/core/commons/subtitleParsers/subtitleParsers.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleSettings.dart';

import '../content.dart';
import '../downloads/transfer.dart' show downloadClient;
 import 'bundled_captions.dart';
import 'engine.dart';
import 'policy.dart';

class CaptionIndex {
  CaptionIndex(this.lines) {
    lines.sort((a, b) => a.start.compareTo(b.start));
    var latest = Duration.zero;
    for (final line in lines) {
      if (line.end > latest) latest = line.end;
      _ends.add(latest);
    }
  }
  final List<Subtitle> lines;
  final _ends = <Duration>[];
  Duration? _from, _until;
  List<Subtitle> _current = const [];

  /// Prefix maxima preserve overlapping karaoke/dialogue when seeking backwards.
  List<Subtitle> at(Duration time) {
    if (_from != null && time >= _from! && (_until == null || time < _until!))
      return _current;
    var lo = 0, hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_ends[mid] <= time) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    _from = time;
    _until = null;
    final active = <Subtitle>[];
    for (var i = lo; i < lines.length; i++) {
      final line = lines[i];
      if (line.start > time) {
        if (_until == null || line.start < _until!) _until = line.start;
        break;
      }
      if (line.end > time) {
        active.add(line);
        if (_until == null || line.end < _until!) _until = line.end;
      }
    }
    return _current = active.isEmpty ? const [] : active;
  }
}

Future<CaptionIndex> _parse((Uint8List, SubtitleFormat) data) async {
  final lines = await Subtitleparsers().parseSubs(
    utf8.decode(data.$1),
    data.$2,
  );
  lines.removeWhere(
    (line) => line.end <= line.start || line.dialogue.trim().isEmpty,
  );
  if (lines.isEmpty) throw const FormatException('empty');
  return CaptionIndex(lines);
}

class CatalogCaptions extends ChangeNotifier {
   CatalogCaptions(this._engine, this._strings, String itemId, String account)
     : _itemId = itemId,
       _key =
          'catalog.captions.${sha256.convert(utf8.encode(jsonEncode([account, itemId])))}' {
    _engine.snapshot.addListener(_tick);
    _subscription = _engine.embedded.listen((lines) {
      if (_disposed || !selected.startsWith('embedded:')) return;
      final text = lines.where((s) => s.isNotEmpty).join('\n');
      current.value = text.isEmpty
          ? const []
          : [
              Subtitle(
                dialogue: text,
                start: Duration.zero,
                end: _engine.duration,
              ),
            ];
    });
  }
  final CatalogEngine _engine;
  final AppLocalizations _strings;
   final String _key, _itemId;
   static const _bundledId = 'bundled:id';
   CaptionIndex? _bundled;
  late final StreamSubscription<List<String>> _subscription;
  final current = ValueNotifier<List<Subtitle>>(const []);
  final _external = <String, ContentData>{};
  final _failed = <String>{};
  CaptionIndex? _index;
  int _generation = 0;
  http.Client? _client;
  bool _disposed = false;
  bool localStyle = false, busy = false;
  String selected = 'off';
  String? _savedTrack;
  bool _globalOff = false;
  List<NovaSubtitleTrack> tracks = const [];
  SubtitleSettings style = const SubtitleSettings();
  Timer? _write, _expiry;
   String? get credit => selected == _bundledId
       ? 'Nova · Bahasa Indonesia · Wikimedia Commons'
       : _external[selected]?['license'] as String?;
  String? get creditUrl => _external[selected]?['creditUrl'] as String?;
  bool _dirty = false;
  SubtitleSettings get _global =>
      userPreferences?.subtitleSettings ?? const SubtitleSettings();

  Future<void> restore() async {
    final box = await appBox();
    if (userPreferences == null) {
      final stored = await UserPreferences.getUserPreferences();
      userPreferences ??= stored;
    }
    if (_disposed) return;
    final data = box.get(_key);
    _globalOff = box.get('catalog.captions.off') == true;
    if (data is Map && data['style'] is Map) {
      localStyle = true;
      style = SubtitleSettings.fromMap(data['style'] as Map);
      _savedTrack = data['track'] as String?;
    } else {
      style = _global;
      _savedTrack = _globalOff ? 'off' : null;
    }
  }

  void clear() {
    _generation++;
    _expiry?.cancel();
    _client?.close();
    _client = null;
    busy = false;
    selected = 'off';
    _external.clear();
     _bundled = null;
    _failed.clear();
    tracks = const [];
    _index = null;
    current.value = const [];
  }

   void configure(
     ContentSource source, {
     required bool offline,
     required String unitId,
   }) {
     clear();
     if (source.provider == 'commonsdrama' &&
         hasIndonesianCaptions(_itemId) &&
         sourceRejection(source, offline: offline) == null) {
       final cues = indonesianIntertitles(_itemId, unitId, _engine.duration);
       if (cues != null) _bundled = CaptionIndex(cues);
     }
    final urls = <String>{};
    for (final data in source.subtitles) {
      final row = ContentSource.fromMap(data);
      if (!const {
            'srt',
            'vtt',
            'ass',
            'ssa',
          }.contains(row.format.toLowerCase()) ||
          row.license.isEmpty ||
          protectedMedia(row.data) ||
          offline && !row.downloadable ||
          row.expired ||
          row.data['expiresAt'] != null && row.expiresAt == null ||
          mediaUri(row.url, offline: offline) == null ||
          !urls.add(row.url))
        continue;
      _external['external:${_external.length}'] = data;
    }
    updateTracks();
    unawaited(_engine.setSubtitleOffset(style.offset));
    unawaited(_chooseDefault());
  }

  void updateTracks() {
    final list = <NovaSubtitleTrack>[
      NovaSubtitleTrack(id: 'off', label: _strings.subSelectorOff, isOff: true),
    ];
    void add(String id, String? title, String? language, String? format) {
      final label = [
        if (title?.isNotEmpty == true) title,
        if (language?.isNotEmpty == true && language != title) language,
        if (format?.isNotEmpty == true) format!.toUpperCase(),
      ].join(' · ');
      list.add(
        NovaSubtitleTrack(
          id: id,
          label: label.isEmpty
              ? '${_strings.pcSubtitles} ${list.length}'
              : label,
          language: language ?? '',
        ),
      );
    }

    for (final track in _engine.tracks.value.subtitle) {
      if (track.id == 'auto' || track.id == 'no' || track.uri || track.data)
        continue;
      add('embedded:${track.id}', track.title, track.language, track.codec);
    }
     if (_bundled != null) add(_bundledId, 'Bahasa Indonesia', 'id', 'Nova');
    for (final entry in _external.entries) {
      final row = ContentSource.fromMap(entry.value);
      add(entry.key, row.label, row.language, row.format);
    }
    final firstTracks = tracks.isEmpty;
    tracks = list;
    notifyListeners();
    if (firstTracks || busy || _savedTrack == 'off') return;
    final currentTrack = tracks.where((t) => t.id == selected).firstOrNull;
    if (currentTrack == null ||
        currentTrack.isOff ||
        _trackKey(currentTrack) != _savedTrack &&
            subtitleLanguage(currentTrack) !=
                languageCode(style.defaultLanguage)) {
      unawaited(_chooseDefault());
    }
  }

  Future<void> _chooseDefault() async {
    final saved = _savedTrack;
    if (saved == 'off') {
      await select(tracks.first, remember: false);
      return;
    }
    final available = tracks.where((t) => !_failed.contains(t.id)).toList();
    final preferred =
        available.where((t) => _trackKey(t) == saved).firstOrNull ??
        preferredSubtitle(available, style.defaultLanguage);
    final next = preferred ?? tracks.first;
    if (selected != next.id) await select(next, remember: false);
  }

  String _trackKey(NovaSubtitleTrack track) =>
      track.isOff ? 'off' : '${track.language}:${track.label}';

  Future<void> select(NovaSubtitleTrack track, {bool remember = true}) async {
    if (_disposed || !_engine.ready || !tracks.contains(track)) return;
    final gen = ++_generation;
    _expiry?.cancel();
    _client?.close();
    final row = _external[track.id];
    _index = null;
    current.value = const [];
    selected = track.id;
    busy = row != null;
    notifyListeners();
    try {
      await _engine.selectEmbedded(
        track.id.startsWith('embedded:') ? track.id.substring(9) : null,
      );
      if (gen != _generation) return;
       if (track.id == _bundledId) {
         _index = _bundled;
         _tick();
       } else if (row != null) {
         final source = ContentSource.fromMap(row);
        final index = await _load(source);
        if (gen != _generation) return;
        if (source.expired) throw const ContentFailure('expired');
        final expires = source.expiresAt;
        if (expires != null) _expireTrack(track.id, expires);
        _index = index;
        _tick();
      }
      if (remember) {
        _savedTrack = _trackKey(track);
        if (!localStyle) _globalOff = track.isOff;
        final language = subtitleLanguage(track);
        if (!track.isOff && language.isNotEmpty) {
          style = style.copyWith(
            defaultLanguage: switch (language) {
              'id' => 'Indonesia',
              'ja' => 'Jepang',
              'en' => 'English',
              _ => language,
            },
          );
        }
        _persist();
      }
      busy = false;
      notifyListeners();
    } on Exception {
      if (gen != _generation) return;
      busy = false;
      _failed.add(track.id);
      if (_failed.length == 1 || remember)
        AppNotification.warning(_strings.nvpCaptionFailed);
      if (!track.isOff) {
        await _chooseDefault();
      } else {
        notifyListeners();
      }
    }
  }

  void _expireTrack(String id, DateTime deadline) {
    final left = deadline.difference(DateTime.now());
    const day = Duration(days: 1);
    _expiry = Timer(left > day ? day : left, () {
      if (_disposed || selected != id) return;
      if (deadline.isAfter(DateTime.now())) {
        _expireTrack(id, deadline);
        return;
      }
      _external.remove(id);
      _index = null;
      current.value = const [];
      updateTracks();
    });
  }

  Future<CaptionIndex> _load(ContentSource source) async {
    const limit = 4 * 1024 * 1024;
    const deadline = Duration(seconds: 12);
    if (source.expired) throw const ContentFailure('expired');
    final uri = Uri.parse(source.url);
    final client = _client = uri.scheme == 'file' ? null : downloadClient();
    final timeout = client == null ? null : Timer(deadline, client.close);
    final bytes = BytesBuilder(copy: false);
    try {
      final Stream<List<int>> stream;
      if (client == null) {
        stream = File.fromUri(uri).openRead();
      } else {
        final response = await client
            .send(
              http.Request('GET', uri)
                ..followRedirects = false
                ..headers[HttpHeaders.acceptEncodingHeader] = 'identity',
            )
            .timeout(deadline);
        if (response.statusCode != 200 || (response.contentLength ?? 0) > limit)
          throw const ContentFailure('unavailable');
        stream = response.stream;
      }
      await for (final part in stream.timeout(deadline)) {
        if (bytes.length + part.length > limit)
          throw const ContentFailure('too_large');
        bytes.add(part);
      }
    } finally {
      timeout?.cancel();
      client?.close();
      if (identical(_client, client)) _client = null;
    }
    return compute(_parse, (
      bytes.takeBytes(),
      SubtitleFormat.fromName(source.format),
    ));
  }

  void _tick() {
    final index = _index;
    if (index == null) return;
    current.value = index.at(
      _engine.snapshot.value.position +
          Duration(milliseconds: (style.offset * 1000).round()),
    );
  }

  void update(SubtitleSettings next) {
    if (next.offset != style.offset)
      unawaited(_engine.setSubtitleOffset(next.offset));
    style = next;
    _tick();
    notifyListeners();
    _persist();
  }

  Future<void> setOverride(bool enabled) async {
    if (enabled == localStyle || _disposed) return;
    await _flush();
    if (_disposed) return;
    localStyle = enabled;
    if (!enabled) {
      try {
        final box = await appBox();
        await box.delete(_key);
      } on Exception {
        localStyle = true;
        if (!_disposed) AppNotification.warning(_strings.nvpSaveFailed);
        return;
      }
      if (_disposed) return;
      style = _global;
      _savedTrack = _globalOff ? 'off' : null;
      unawaited(_engine.setSubtitleOffset(style.offset));
      if (tracks.isNotEmpty) await _chooseDefault();
    } else {
      _persist();
    }
    if (!_disposed) notifyListeners();
  }

  void _persist() {
    _dirty = true;
    _write?.cancel();
    _write = Timer(const Duration(milliseconds: 350), _flush);
  }

  Future<void> _flush() async {
    _write?.cancel();
    if (!_dirty) return;
    _dirty = false;
    final settings = style;
    final override = localStyle;
    final saved = _savedTrack;
    try {
      final box = await appBox();
      if (override) {
        await box.put(_key, {'style': settings.toMap(), 'track': saved});
      } else {
        if (!await UserPreferences.saveUserPreferences(
          UserPreferencesModal(subtitleSettings: settings),
        )) {
          if (!_disposed) AppNotification.warning(_strings.nvpSaveFailed);
          return;
        }
        await box.put('catalog.captions.off', _globalOff);
      }
    } on Exception {
      if (!_disposed) AppNotification.warning(_strings.nvpSaveFailed);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_flush());
    _engine.snapshot.removeListener(_tick);
    unawaited(_subscription.cancel());
    clear();
    current.dispose();
    super.dispose();
  }
}
