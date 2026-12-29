import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/models/subtitle.dart';
import 'package:kumaanime/services/subtitleLabels.dart';
import 'package:kumaanime/services/subtitle_provider.dart';
import 'package:kumaanime/services/subtitle_repository.dart';
import 'package:kumaanime/services/subtitle_service.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart' as model;

class SubtitleController extends ChangeNotifier {
  SubtitleController({SubtitleRepository? repository, SubtitleService? service})
    : _repository = repository ?? ApiSubtitleRepositoryImpl(),
      _service = service ?? SubtitleService();

  final SubtitleRepository _repository;
  final SubtitleService _service;
  int _generation = 0;
  List<SubtitleTrack> _availableTracks = const [];
  SubtitleTrack? _selectedTrack;
  List<model.Subtitle> _parsedSubtitles = const [];
  bool _isLoading = false;
  String? _errorMessage;

  List<SubtitleTrack> get availableTracks => _availableTracks;
  SubtitleTrack? get selectedTrack => _selectedTrack;
  List<model.Subtitle> get parsedSubtitles => _parsedSubtitles;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  int _begin() {
    final request = ++_generation;
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();
    return request;
  }

  void _finish(int request, [String? error]) {
    if (request != _generation) return;
    _isLoading = false;
    _errorMessage = error;
    notifyListeners();
  }

  Future<void> loadSubtitlesForEpisode(
    int animeId,
    int episodeNumber,
    String defaultLang, {
    String? streamSubtitleUrl,
    String? streamSubtitleFormat,
    Map<String, String>? headers,
    String? title,
    List<String> altTitles = const [],
    ContentKind contentKind = ContentKind.anime,
  }) async {
    _parsedSubtitles = const [];
    _selectedTrack = null;
    _availableTracks = const [];
    final request = _begin();
    final tracks = <String, SubtitleTrack>{};
    if (streamSubtitleUrl != null && streamSubtitleUrl.isNotEmpty) {
      final url = streamSubtitleUrl.toLowerCase();
      final format = streamSubtitleFormat?.trim().toLowerCase();
      tracks[streamSubtitleUrl] = SubtitleTrack(
        language: 'Subtitle Bawaan',
        url: streamSubtitleUrl,
        format: format != null && format.isNotEmpty
            ? format
            : url.contains('.ass') || url.contains('.ssa')
            ? 'ass'
            : url.contains('.srt')
            ? 'srt'
            : 'vtt',
      );
    }
    try {
      final results = await _repository.fetchSubtitleTracks(
        animeId,
        episodeNumber,
        title: title,
        altTitles: altTitles,
        contentKind: contentKind,
      );
      if (request != _generation) return;
      for (final track in results) {
        if (track.url.isNotEmpty) tracks.putIfAbsent(track.url, () => track);
      }
    } on Exception {
      // A stream-provided track can still work without the external catalog.
      if (request != _generation) return;
    }
    _availableTracks = tracks.values.toList(growable: false);
    if (tracks.isEmpty) {
      _finish(request, 'Subtitle belum tersedia');
      return;
    }
    final ordered = <SubtitleTrack>{};
    for (final lang in [defaultLang, 'Indonesia', 'Jepang', 'English']) {
      final wanted = SubtitleLabels.languageName(lang).toLowerCase();
      for (final track in _availableTracks) {
        if (SubtitleLabels.languageName(track.language).toLowerCase() ==
            wanted) {
          ordered.add(track);
          break;
        }
      }
    }
    ordered.addAll(_availableTracks);
    await _select(request, ordered, headers);
  }

  Future<void> manualSearch(String query, int episodeNumber) async {
    if (query.trim().isEmpty) return;
    final request = _begin();
    try {
      final results = await _repository.fetchSubtitleTracks(
        0,
        episodeNumber,
        title: query.trim(),
      );
      if (request != _generation) return;
      final urls = <String>{};
      _availableTracks = [
        ..._availableTracks.where((t) => t.source == null),
        ...results,
      ].where((track) => urls.add(track.url)).toList(growable: false);
      _finish(request, results.isEmpty ? 'Subtitle tidak ditemukan' : null);
    } on Exception {
      _finish(request, 'Pencarian subtitle gagal');
    }
  }

  Future<void> _select(
    int request,
    Iterable<SubtitleTrack> candidates,
    Map<String, String>? headers,
  ) async {
    for (final track in candidates) {
      if (request != _generation) return;
      try {
        final cues = await _service.loadAndParseSubtitle(
          track,
          headers: headers,
        );
        if (request != _generation) return;
        if (cues.isEmpty) continue;
        _parsedSubtitles = cues;
        _selectedTrack = track;
        _finish(request);
        return;
      } on Exception {
        continue;
      }
    }
    _finish(request, 'Gagal memuat subtitle');
  }

  Future<void> changeTrack(
    SubtitleTrack? track, {
    Map<String, String>? headers,
  }) async {
    if (track == null) {
      _selectedTrack = null;
      _parsedSubtitles = const [];
      _finish(++_generation);
      return;
    }
    await _select(_begin(), [track], headers);
  }

  void clear() {
    _availableTracks = const [];
    _selectedTrack = null;
    _parsedSubtitles = const [];
    _finish(++_generation);
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}
