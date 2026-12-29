import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_catalog.dart';
import 'package:kumaanime/features/content/content.dart';

class _CatalogEngine extends ContentRepository {
  _CatalogEngine(this.details);
  final Map<String, ContentData> details;
  @override
  Future<ContentUnit> resolve(
    String id,
    String unitId, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async => ContentUnit.fromMap(details[id]!['resolved']);

  @override
  Future<ContentItem> detail(
    String id, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async {
    final data = details[id];
    if (data == null) throw const ContentFailure('not-found');
    return ContentItem.fromMap(data);
  }
}

class _Tracks extends RequestCatalog {
  _Tracks(this.results);
  final List<RequestSuggestion> results;

  @override
  Future<List<RequestSuggestion>> search(
    RequestCategory category,
    String query,
  ) async => results;
}

void main() {
  test('anime search result carries original title, type and plain-text preview without losing Unicode', () {
    final item = RequestSuggestion.anime({
      'id': 31,
      'title': {'romaji': 'Yoru', 'native': '夜に'},
      'format': 'OVA',
      'status': 'NOT_YET_RELEASED',
      'episodes': 2,
      'coverImage': {'large': 'https://example.org/ova.png'},
      'description': 'A &amp; B <b>explore</b> 東京',
      'genres': ['Drama', 'Adventure'],
      'startDate': {'year': 2030},
      'studios': {
        'nodes': [
          {'name': 'Studio A'},
          {'name': 'Studio B'},
        ],
      },
    });
    final content = item.content;
    expect(content.title, 'Yoru');
    expect(content.altTitle, '夜に');
    expect(content.synopsis, 'A & B explore 東京');
    expect(content.creator, 'Studio A, Studio B');
    expect(content.genre, 'Drama, Adventure');
    expect(content.poster, 'https://example.org/ova.png');
    expect(content.year, 2030);
    expect(content.type, RequestContentType.ova);
    expect(content.count, 2);
    expect(content.releaseStatus, 'Upcoming');
    expect(
      item.matches(
        const ContentRequest(
          id: '',
          requesterId: '',
          title: '夜に',
          type: RequestContentType.ova,
        ),
      ),
      isTrue,
    );
    expect(
      item.matches(
        const ContentRequest(
          id: '',
          requesterId: '',
          title: '夜に',
          type: RequestContentType.tv,
        ),
      ),
      isFalse,
    );
    expect(
      item.matches(
        const ContentRequest(
          id: '',
          requesterId: '',
          title: 'Yoru',
          year: 2020,
          type: RequestContentType.ova,
        ),
      ),
      isFalse,
    );
  });

  test('movie evidence excludes generic self-links, unrelated detail pages and remakes', () {
    final film = Lk21Film(
      filmId: 'spring-2024',
      title: 'Spring',
      year: 2024,
      poster: '',
      duration: '01:45:00',
    );
    Lk21FilmDetail detail({
      String year = '2024',
      String title = 'Spring',
      bool source = true,
    }) => Lk21FilmDetail(
      title: title,
      filmId: film.filmId,
      poster: 'https://example.org/poster',
      year: year,
      synopsis: 'A city in spring.',
      director: 'M. Han',
      genres: [Lk21Genre(title: 'Drama', genreId: '1')],
      episodeList: [
        EpisodeDetails(
          episodeLink: 'https://example.org/spring-2024',
          episodeNumber: 1,
        ),
      ],
      embedUrls: [if (source) 'https://example.org/embed/film'],
    );
    expect(hasFilmSource(film, detail(source: false)), isFalse);
    final trailerOnly = detail(source: false);
    trailerOnly.embedUrls.add('https://www.youtube.com/embed/trailer');
    expect(hasFilmSource(film, trailerOnly), isFalse);
    expect(hasFilmSource(film, detail(year: '2019')), isFalse);
    expect(hasFilmSource(film, detail(title: 'Spring 2')), isFalse);
    expect(hasFilmSource(film, detail()), isTrue);
    final content = RequestSuggestion.video(film, detail()).content;
    expect(content.count, 105);
    expect(content.genre, 'Drama');
    expect(content.creator, 'M. Han');
    expect(content.releaseStatus, 'Finished');
    expect(content.synopsis, 'A city in spring.');
    expect(content.poster, 'https://example.org/poster');
  });

  test(
    'series count is episodic; a movie page cannot stand in for an episode',
    () {
      final film = Lk21Film(
        filmId: 'tv/rain',
        title: 'Rain',
        type: 'series',
        poster: '',
        duration: 'Eps: 8',
      );
      Lk21FilmDetail detail(String path) => Lk21FilmDetail(
        filmId: film.filmId,
        title: film.title,
        poster: '',
        synopsis: '',
        episodeList: [
          EpisodeDetails(
            episodeLink: 'https://example.org/$path',
            episodeNumber: 1,
          ),
        ],
      );
      expect(hasFilmSource(film, detail('tv/rain')), isFalse);
      expect(hasFilmSource(film, detail('eps/rain-1')), isTrue);
      final item = RequestSuggestion.video(film, detail('eps/rain-1'));
      expect(item.content.type, RequestContentType.series);
      expect(item.content.count, 8);
      expect(item.content.releaseStatus, 'Airing');
      expect(
        item.matches(
          const ContentRequest(
            id: '',
            requesterId: '',
            category: RequestCategory.film,
            type: RequestContentType.movie,
            title: 'Rain',
          ),
        ),
        isFalse,
      );
    },
  );

  test(
    'matching anime text alone cannot redirect to another year or subtype',
    () async {
      final result = RequestSuggestion.anime({
        'id': 17,
        'title': {'english': 'Spring'},
        'format': 'TV',
        'startDate': {'year': 2020},
      });
      final catalog = _Tracks([result]);
      expect(
        await catalog.available(
          const ContentRequest(
            id: '',
            requesterId: '',
            title: 'Spring',
            year: 1999,
          ),
        ),
        isNull,
      );
      expect(
        await catalog.available(
          const ContentRequest(
            id: '',
            requesterId: '',
            title: 'Spring',
            type: RequestContentType.animeMovie,
          ),
        ),
        isNull,
      );
    },
  );

  test(
    'music requires an unambiguous artist/version and playable duration',
    () async {
      RequestSuggestion song(String artist, String id, {int seconds = 182}) =>
          RequestSuggestion.music(
            MusicTrack.youtube(
              videoId: id,
              title: '夜の空',
              artist: artist,
              seconds: seconds,
            )!,
            (description: 'Live version', genre: 'Indie', releaseYear: 2024),
          );
      final first = song('A', 'firstTrack1');
      final second = song('B', 'secondSong2');
      final catalog = _Tracks([first, second]);
      ContentRequest request(
        String creator, {
        String title = '夜の空',
        int count = 0,
      }) => ContentRequest(
        id: '',
        requesterId: '',
        category: RequestCategory.music,
        type: RequestContentType.music,
        title: title,
        creator: creator,
        count: count,
      );
      expect(first.content.genre, 'Indie');
      expect(first.content.synopsis, 'Live version');
      expect(first.content.year, 2024);
      expect(await catalog.available(request('')), isNull);
      expect(
        await catalog.available(request('A', title: '夜の空 (remix)')),
        isNull,
      );
      expect(await catalog.available(request('A', count: 170)), isNull);
      expect(
        await _Tracks([song('A', 'firstTrack1', seconds: 0)])
            .available(request('A')),
        isNull,
      );
      final match = await catalog.available(request('B'));
      expect((match as NovaTrack).track.id, 'secondSong2');
    },
  );

  test('catalog aliases preserve reading type, chapter metadata and canonical identity', () {
    final item = RequestSuggestion.catalog(
      ContentItem.fromMap({
        'id': 'catalog:book',
        'kind': 'manhwa',
        'title': 'The Moon',
        'originalTitle': '달빛',
        'aliases': ['Moonlight'],
        'year': 2022,
        'authors': ['Kim'],
        'chapterCount': 450,
        'episodeCount': 18,
        'status': 'ongoing',
        'poster': 'http://example.org/untrusted.jpg',
      }),
    );
    expect(item.content.category, RequestCategory.manhwa);
    expect(item.content.type, RequestContentType.manhwa);
    expect(item.content.count, 450);
    expect(item.content.creator, 'Kim');
    expect(item.content.releaseStatus, 'Airing');
    expect(item.content.poster, isEmpty);
    expect(item.hasTitle('달빛'), isTrue);
    expect(item.hasTitle('Moonlight'), isTrue);
    expect(item.hasTitle('Moonlight 2'), isFalse);
    expect(
      item.matches(
        const ContentRequest(
          id: '',
          requesterId: '',
          title: 'Moonlight',
          category: RequestCategory.manhwa,
          type: RequestContentType.manhwa,
          year: 2023,
        ),
      ),
      isFalse,
    );
    final request = ContentRequest.fromMap({
      ...item.content.toMap(),
      'status': 'completed',
      'contentId': item.item!.id,
    }, 'requestId');
    expect(request.toMap()['contentId'], 'catalog:book');
    expect(request.submissionFields(), isNot(contains('contentId')));
  });

  test('catalog movie duration and anime episodes keep separate units', () {
    final movie = RequestSuggestion.catalog(
      ContentItem.fromMap({
        'id': 'catalog:film',
        'kind': 'movie',
        'title': 'One',
        'duration': 128,
        'episodeCount': 1,
        'directors': ['Lee'],
      }),
    ).content;
    final special = RequestSuggestion.catalog(
      ContentItem.fromMap({
        'id': 'catalog:show',
        'kind': 'anime',
        'title': 'One',
        'duration': 24,
        'episodeCount': 3,
        'format': 'OVA',
      }),
    ).content;
    final book = RequestSuggestion.catalog(
      ContentItem.fromMap({
        'id': 'catalog:book',
        'kind': 'manga',
        'title': 'Hokusai Manga',
        'year': 1814,
      }),
    ).content;
    expect(book.year, 1814);
    expect(movie.count, 128);
    expect(movie.creator, 'Lee');
    expect(movie.type, RequestContentType.movie);
    expect(special.count, 3);
    expect(special.type, RequestContentType.ova);
  });

  test('expired streams and metadata are not advertised as playable; licensed alternatives open by ID', () async {
    const base = {
      'id': 'catalog:one',
      'title': 'One',
      'kind': 'movie',
      'year': 2020,
    };
    const stream = {
      'provider': 'film',
      'license': 'CC0',
      'format': 'webm',
      'url': 'https://example.org/watch.webm',
    };
    final engine = _CatalogEngine({
      'catalog:one': base,
      'film:one': {
        ...base,
        'id': 'film:one',
        'sources': [
          {...stream, 'expiresAt': 1},
        ],
      },
    });
    addTearDown(engine.close);
    final catalog = RequestCatalog(engine: engine);
    final selection = RequestSuggestion.catalog(
      ContentItem.fromMap({
        ...base,
        'providers': [
          {'id': 'film:one', 'playable': true},
        ],
      }),
    );
    final request = selection.content;
    final metadata =
        await catalog.available(request, selected: selection) as NovaListing;
    expect(metadata.available, isFalse);
    engine.details['film:one']!['sources'] = [stream];
    final watch =
        await catalog.available(request, selected: selection) as NovaListing;
    expect(watch.available, isTrue);
    expect(watch.item.id, 'film:one');
    final completed = ContentRequest.fromMap({
      ...request.toMap(),
      'status': 'completed',
      'contentId': 'film:one',
    }, 'request');
    final opened = await catalog.available(completed) as NovaListing;
    expect(opened.item.id, watch.item.id);
    engine.details['film:one']!['year'] = 2024;
    final mismatch =
        await catalog.available(request, selected: selection) as NovaListing;
    expect(mismatch.available, isFalse);
  });

  test('completed comics require a matching title, intact chapter and a current reader grant', () async {
    const request = ContentRequest(
      id: 'request',
      requesterId: 'member',
      title: 'Garden',
      year: 2025,
      category: RequestCategory.comic,
      type: RequestContentType.comic,
      status: RequestStatus.completed,
      contentId: 'comic:garden',
    );
    const chapter = {
      'id': 'one',
      'license': 'CC0',
      'pages': ['https://example.org/page.jpg'],
    };
    final engine = _CatalogEngine({});
    addTearDown(engine.close);
    final catalog = RequestCatalog(engine: engine);
    Future<NovaListing?> check(ContentData overrides, {int year = 2025}) async {
      engine.details[request.contentId] = {
        'id': request.contentId,
        'kind': 'comic',
        'title': 'Taman',
        'aliases': ['Garden'],
        'year': year,
        'units': [
          {...chapter, ...overrides},
        ],
      };
      return await catalog.available(request) as NovaListing?;
    }

    expect((await check({}))?.available, isTrue);
    expect(await check({}, year: 2000), isNull);
    engine.details[request.contentId] = {
      'id': request.contentId,
      'kind': 'comic',
      'title': 'Garden',
      'year': 2025,
      'playable': true,
      'units': [
        {'id': 'one', 'pageCount': 2, 'resolvable': true},
      ],
      'resolved': chapter,
    };
    expect(
      (await catalog.available(request) as NovaListing).available,
      isFalse,
    );
    for (final invalid in <ContentData>[
      {'expiresAt': 1},
      {'expiresAt': 'bad'},
      {'pageCount': 2},
      {'license': ''},
      {'playable': false},
      {'encrypted': true},
      {'release': '2999-01-01'},
      {
        'pages': ['https://example.org/page.jpg', ''],
      },
    ]) {
      expect((await check(invalid))?.available, isFalse, reason: '$invalid');
    }
  });

  test('rejects malformed and credentialed links before opening content', () {
    for (final link in [
      'http://example.org',
      'https:///path',
      'https://u:p@example.org',
      'https://example.org/has space',
      'https://example.org:65536',
      'https://example.org/${'x' * 2048}',
    ]) {
      expect(requestHttpsUri(link), isNull, reason: link);
    }
    expect(
      requestHttpsUri('https://example.org/watch?id=42')?.queryParameters['id'],
      '42',
    );
    expect(sameRequestTitle('Live  Vol. 2', 'live vol. 2'), isTrue);
    expect(sameRequestTitle('Live (Part II)', 'Live'), isFalse);
    expect(sameRequestTitle('世界', '夜空'), isFalse);
  });
}
