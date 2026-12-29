import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_metadata.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/playback/policy.dart'
    show protectedMedia, sourceRejection;
import 'package:kumaanime/features/content/reader/reading.dart'
    show validateChapter;

export 'request_metadata.dart';

sealed class NovaMatch {
  const NovaMatch();
}

final class NovaListing extends NovaMatch {
  const NovaListing(this.item, {required this.available});
  final ContentItem item;
  final bool available;
}

final class NovaTrack extends NovaMatch {
  const NovaTrack(this.track);
  final MusicTrack track;
}

/// Metadata matches and verified playback are deliberately separate states.
class RequestCatalog {
  RequestCatalog({MusicRepository? music, ContentRepository? engine})
    : _music = music,
      _engine = engine ?? ContentRepository.instance;

  static final shared = RequestCatalog();
  static final _byMusic = Expando<RequestCatalog>();
  static RequestCatalog forMusic(MusicRepository? music) =>
      music == null ? shared : _byMusic[music] ??= RequestCatalog(music: music);

  final MusicRepository? _music;
  final ContentRepository _engine;
  static const _probe = Duration(seconds: 6);

  Future<List<RequestSuggestion>> search(
    RequestCategory category,
    String query,
  ) async {
    final q = query.trim();
    if (!RequestLimits.validTitleLength(q)) return const [];
    if (category == RequestCategory.music) return _tracks(q);
    final page = await _engine.search(query: q, kind: category.catalogKind);
    if (page.items.isEmpty && page.unavailable.isNotEmpty) {
      throw const ContentFailure('unavailable');
    }
    return [
      for (final item in page.items)
        if (item.kind.name == category.catalogKind &&
            RequestLimits.validTitleLength(item.title))
          RequestSuggestion.catalog(item),
    ];
  }

  Future<List<RequestSuggestion>> _tracks(String q) async {
    final music = _music;
    if (music == null) throw StateError('Music unavailable');
    // Use Music's own cache and source policies (including quota and data
    // saver). A failure in one catalog must not hide the other one's tracks.
    Object? failure;
    Future<List<MusicTrack>> load(MusicSourceType source) async {
      try {
        return await music.loadShelfTracks(q, source: source).timeout(_probe);
      } on Exception catch (error) {
        failure = error;
        return const [];
      }
    }

    final lists = await Future.wait([
      load(MusicSourceType.youtube),
      load(MusicSourceType.audius),
    ]);
    if (failure != null && lists.every((list) => list.isEmpty)) throw failure!;
    return [
      for (var i = 0; i < lists[0].length || i < lists[1].length; i++)
        for (final list in lists)
          if (i < list.length && list[i].title.length >= 2)
            RequestSuggestion.music(list[i]),
    ];
  }

  Future<RequestSuggestion> enrich(RequestSuggestion item) async {
    if (item.track case final track?) {
      final metadata = await _music!
          .fetchRequestMetadata(track)
          .timeout(_probe);
      return RequestSuggestion.music(track, metadata);
    }
    if (item.item case final preview?) {
      final detail = await _engine.detail(preview.id);
      if (preview.id != detail.id ||
          preview.kind != detail.kind ||
          preview.year > 0 && detail.year > 0 && preview.year != detail.year) {
        throw const FormatException('Mismatched content');
      }
      final full = RequestSuggestion.catalog(
        preview.data['providers'] == null
            ? detail
            : ContentItem.fromMap({
                ...detail.data,
                'providers': preview.data['providers'],
              }),
      );
      if (!full.hasTitle(item.content.title))
        throw const FormatException('Different title');
      return full;
    }
    return item;
  }

  Future<NovaMatch?> available(
    ContentRequest request, {
    RequestSuggestion? selected,
  }) async {
    if (request.title.trim().length < 2) return null;
    if (request.status == RequestStatus.completed &&
        request.contentId.isNotEmpty) {
      final item = await _engine.detail(request.contentId);
      if (item.id != request.contentId ||
          item.kind.name != request.category.catalogKind ||
          !RequestSuggestion.catalog(item).matches(request))
        return null;
      return _listing(item);
    }
    final candidates = selected != null && selected.matches(request)
        ? [selected]
        : await search(request.category, request.title);
    final hit = candidates.where((item) => item.matches(request)).singleOrNull;
    if (hit == null) return null;
    if (hit.track case final track?) {
      if (track.seconds <= 0) return null;
      if (request.year > 0 && hit.content.year == 0) {
        final full = await enrich(hit);
        if (full.content.year != request.year) return null;
      }
      return NovaTrack(track);
    }
    if (hit.item == null) return null;
    final full = await enrich(hit);
    if (!full.matches(request) ||
        request.year > 0 && full.content.year != request.year ||
        request.creator.isNotEmpty && full.content.creator.isEmpty)
      return null;
    final item = full.item!;
    final alternatives = item
        .rows('providers')
        .where(
          (row) =>
              row['playable'] == true &&
              row['id'] is String &&
              row['id'] != item.id,
        );
    NovaListing? original;
    try {
      original = await _listing(item);
      if (original.available) return original;
    } on ContentFailure {
      if (alternatives.isEmpty) rethrow;
    }
    for (final row in alternatives.take(2)) {
      try {
        final alternative = await _engine.detail(row['id']);
        if (alternative.id != row['id'] ||
            alternative.kind != item.kind ||
            item.year > 0 && alternative.year != item.year ||
            !RequestSuggestion.catalog(alternative).matches(request))
          continue;
        final listing = await _listing(
          ContentItem.fromMap({
            ...alternative.data,
            'providers': item.data['providers'],
          }),
        );
        if (listing.available) return listing;
      } on ContentFailure {
        continue;
      }
    }
    if (original == null) throw const ContentFailure('unavailable');
    return original;
  }

  Future<NovaListing> _listing(ContentItem item) async {
    final now = DateTime.now();
    bool media(List<ContentSource> sources) => sources.any(
      (source) =>
          source.url != item.trailer &&
          sourceRejection(source, offline: false) == null,
    );
    bool eligible(ContentUnit unit) =>
        unit.id.isNotEmpty &&
        !protectedMedia(unit.data) &&
        (unit.data['release'] == null || unit.release?.isAfter(now) == false) &&
        (unit.data['expiresAt'] == null ||
            unit.expiresAt?.isAfter(now) == true);
    bool available(ContentUnit unit) {
      if (!eligible(unit)) return false;
      if (!item.readable) return media(unit.sources);
      if (unit.pages.isEmpty) return false;
      try {
        validateChapter(unit, id: unit.id, local: false, license: '', now: now);
        return true;
      } on ContentFailure {
        return false;
      }
    }

    final metadata = NovaListing(item, available: false);
    if (protectedMedia(item.data) ||
        item.data['expiresAt'] != null &&
            item.expiresAt?.isAfter(now) != true ||
        const {
          'upcoming',
          'planned',
          'not_yet_released',
          'unreleased',
        }.contains(item.status.toLowerCase()))
      return metadata;
    if (!item.readable && media(item.sources) || item.units.any(available)) {
      return NovaListing(item, available: true);
    }
    final canResolve =
        item.data['playable'] == true || item.data['resolvable'] == true;
    var units = item.units;
    if (canResolve && units.isEmpty)
      units = (await _engine.units(item.id)).items;
    if (units.any(available)) return NovaListing(item, available: true);
    final pending = units
        .where(
          (unit) =>
              eligible(unit) &&
              unit.data['resolvable'] != false &&
              (canResolve ||
                  unit.data['resolvable'] == true ||
                  unit.data['playable'] == true),
        )
        .firstOrNull;
    if (pending == null) return metadata;
    final resolved = await _engine.resolve(item.id, pending.id);
    final expected = pending.integer('pageCount');
    return NovaListing(
      item,
      available:
          resolved.id == pending.id &&
          (!item.readable ||
              expected <= 0 ||
              resolved.pages.length == expected) &&
          available(resolved),
    );
  }
}
