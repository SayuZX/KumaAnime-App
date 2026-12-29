import 'package:kumaanime/core/app/values.dart';
import 'package:graphql/client.dart';

import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/utils.dart';
import 'package:kumaanime/core/data/secureStorage.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/jikan/jikan.dart';
import 'package:kumaanime/core/database/types.dart';

class AnilistApiException implements Exception {
  final String message;
  final int? statusCode;

  const AnilistApiException(this.message, {this.statusCode});

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'AnilistApiException(statusCode: $statusCode, message: $message)';
}

class Anilist extends Database {
  Future<List<AnilistSearchResult>> search(String query) async {
    final gquery = '''
            query {
                Page(perPage: 15) {
                    media(search: "$query", type: ANIME, isAdult: false) {
                        id
                        idMal
                        title {
                            english
                            romaji
                            native
                        }
                        episodes
                        averageScore
                        coverImage {
                            large
                        }
                    }
                }
            }
        ''';
    late final dynamic data;
    try {
      data = await fetchQuery(gquery, RequestType.media);
    } on AnilistApiException {
      return Jikan().search(query);
    }

    List<AnilistSearchResult> searchResults = [];

    if (data.length == 0) {
      return [];
    }

    data.forEach((item) {
      final classified = AnilistSearchResult(
          cover: item['coverImage']['large'],
          id: item['id'],
          idMal: item['idMal'],
          title: {
            'english': item['title']['english'],
            'romaji': item['title']['romaji'],
            'native': item['title']['native'],
          },
          totalEpisodes: item['episodes'],
          rating: item['averageScore'] is int ? item['averageScore'] / 10 : null);
      searchResults.add(classified);
    });

    return searchResults;
  }

  Future<AnilistInfo> getAnimeInfo(int id) async {
    final query = AnilistQueries.infoQuery(id);
    final String? token = await getSecureVal(SecureStorageKey.anilistToken);
    late final dynamic result;
    try {
      result = await Anilist().fetchQuery(query, RequestType.media, token: token);
    } on AnilistApiException {
      return Jikan().getAnimeInfo(id);
    }

    final Map<String, dynamic> info = result[0];

    AnilistInfo convertToIAnimeDetails() {
      final List<Map<String, dynamic>> characters = [];
      info['characters']['edges'].forEach((character) {
        characters.add({
          'name': character['node']['name']['full'],
          'role': character['role'],
          'image': character['node']['image']['large'] ?? character['node']['image']['medium'],
        });
      });

      final List<String> studios = [];

      info['studios']['edges'].forEach((studio) {
        if (studio['node']['isAnimationStudio'] && studio['isMain'] == true) {
          studios.add(studio['node']['name']);
        }
      });

      final List<AnilistAnimeRelatedRecommendation> recommended = [];

      info['recommendations']['nodes'].forEach((recommendation) {
        final rec = recommendation['mediaRecommendation'];
        if (rec != null) {
          recommended.add(
            AnilistAnimeRelatedRecommendation(
                id: rec['id'],
                title: {
                  'english': rec['title']['english'],
                  'romaji': rec['title']['romaji'],
                  'native': rec['title']['native'],
                },
                cover: rec['coverImage']['large'] ?? rec['coverImage']['extraLarge'],
                type: rec['type'],
                rating: rec['averageScore'] is int ? rec['averageScore'] / 10 : null),
          );
        }
      });

      final List<AnilistAnimeRelatedRecommendation> relations = [];

      info['relations']['edges'].forEach((relation) {
        relations.add(AnilistAnimeRelatedRecommendation(
            id: relation['node']['id'],
            title: {
              'english': relation['node']['title']['english'],
              'romaji': relation['node']['title']['romaji'],
              'native': relation['node']['title']['native'],
            },
            cover: relation['node']['coverImage']['large'] ?? relation['node']['coverImage']['extraLarge'],
            type: relation['node']['type'],
            rating: null,
            relationType: relation['relationType']));
      });

      List<String> tags = [];
      info['tags'].forEach((item) {
        tags.add(item['name'].toString());
      });

      final convertedGuy = AnilistInfo(
          title: {
            'english': info['title']['english'],
            'native': info['title']['native'],
            'romaji': info['title']['romaji'],
          },
          aired: {
            'start':
                '${info['startDate']['day'] ?? ''} ${MonthnumberToMonthName(info['startDate']['month'])?['short'] ?? ''} ${info['startDate']['year'] ?? ''}',
            'end':
                '${info['endDate']['day'] ?? ''} ${MonthnumberToMonthName(info['endDate']['month'])?['short'] ?? ''} ${info['endDate']['year'] ?? ''}',
          },
          banner: info['bannerImage'] ?? null,
          cover: info['coverImage']['large'] ?? info['coverImage']['medium'],
          duration: '${info['duration'] ?? ''} minutes',
          episodes: info['episodes'],
          genres: info['genres'],
          characters: characters,
          nextAiringEpisode: (
            airingAt: info['nextAiringEpisode']?['airingAt'] ?? '',
            timeLeft: info['nextAiringEpisode']?['timeUntilAiring'] ?? '',
            episode: info['nextAiringEpisode']?['episode'] ?? '',
          ),
          rating: info['averageScore'] != null ? (info['averageScore'] / 10)?.toDouble() : null,
          recommended: recommended,
          related: relations,
          status: info['status'],
          type: info['type'],
          format: info['format'],
          studios: studios,
          synonyms: info['synonyms'],
          synopsis: info['description'].replaceAll(RegExp(r'<[^>]*>'), "").replaceAll(RegExp(r'\n+'), '\n'),
          tags: tags,
          mediaListStatus: info['mediaListEntry']?['status'],
          progress: info['mediaListEntry']?['progress'],
          listId: info['mediaListEntry']?['id'],
          alternateDatabases: [
            AlternateDatabaseId(database: Databases.anilist, id: id),
            if (info['idMal'] != null) AlternateDatabaseId(database: Databases.mal, id: info['idMal']),
          ]);

      return convertedGuy;
    }

    return convertToIAnimeDetails();
  }

  Future<List<CurrentlyAiringResult>> getCurrentlyAiringAnime() async {
    final query = '''{
            Page(perPage: 40) {
              media(sort: [START_DATE_DESC], type: ANIME, format: TV, status: RELEASING) {
                id
                status
                title {
                  romaji
                  english
                  native
                }
                episodes
                averageScore
                coverImage {
                  large
                }
              }
            }
          }''';

    late final List<dynamic> data;
    try {
      data = await fetchQuery(query, RequestType.media);
    } on AnilistApiException {
      return Jikan().getCurrentlyAiringAnime();
    }

    final List<CurrentlyAiringResult> airingAnimes = [];

    for (final airingAnime in data) {
      airingAnimes.add(
        CurrentlyAiringResult(
          cover: airingAnime['coverImage']['large'],
          id: airingAnime['id'],
          status: airingAnime['status'],
          rating: (airingAnime['averageScore'] ?? 0) / 10,
          title: {
            'english': airingAnime['title']['english'],
            'romaji': airingAnime['title']['romaji'],
            'native': airingAnime['title']['native'],
          },
          episodes: airingAnime['episodes'],
        ),
      );
    }

    return airingAnimes;
  }

  //maybe latest and not recentlyUpdatedAnime!
  Future<List<RecentlyUpdatedResult>> recentlyUpdated() async {
    final timeMs = (new DateTime.now().millisecondsSinceEpoch ~/ 1000) - 10000;
    final query = '''{
        Page(perPage: 25) {
    airingSchedules (airingAt_greater: 0, airingAt_lesser: $timeMs, sort: TIME_DESC) {
      episode
      media {
        title {
          english
          romaji
          native
        }
        status
        id
        type
        bannerImage
        coverImage {
          large
        }
        genres
        averageScore
        countryOfOrigin
        isAdult
      }
    }
  }
}''';
    late final dynamic res;
    try {
      res = await fetchQuery(query, RequestType.recentlyUpdatedAnime);
    } on AnilistApiException {
      return Jikan().recentlyUpdated();
    }
    final List<dynamic> recentlyUpdatedAnimes = res;

    final List<RecentlyUpdatedResult> trendingList = [];

    for (final recentlyUpdatedAnime in recentlyUpdatedAnimes) {
      if (recentlyUpdatedAnime['media']['isAdult'] == true || recentlyUpdatedAnime['media']['countryOfOrigin'] != "JP")
        continue;
      final RecentlyUpdatedResult data = RecentlyUpdatedResult(
        episode: recentlyUpdatedAnime['episode'],
        title: {
          'english': recentlyUpdatedAnime['media']['title']['english'],
          'romaji': recentlyUpdatedAnime['media']['title']['romaji'],
          'native': recentlyUpdatedAnime['media']['title']['native'],
        },
        id: recentlyUpdatedAnime['media']['id'],
        releaseStatus: recentlyUpdatedAnime['media']['status'],
        type: recentlyUpdatedAnime['media']['type'],
        banner: recentlyUpdatedAnime['media']['banner'],
        cover: recentlyUpdatedAnime['media']['coverImage']['large'] ?? '',
        genres: recentlyUpdatedAnime['media']['genres'],
        rating: recentlyUpdatedAnime['media']['averageScore'],
      );
      trendingList.add(data);
    }
    return trendingList;
  }

  Future<List<TrendingResult>> getTrending() async {
    final gquery = '''
            query {
                Page(perPage: 25) {
                    media(type: ANIME, sort: TRENDING_DESC, isAdult: false, season: ${getCurrentSeason()}) {
                        id
                        title {
                            english
                            romaji
                            native
                        }
                        genres
                        averageScore
                        bannerImage
                        coverImage {
                            large
                        }
                    }
                }
            }
        ''';
    late final List<dynamic> trendings;
    try {
      trendings = await fetchQuery(gquery, RequestType.media);
    } on AnilistApiException {
      return Jikan().getTrending();
    }

    final List<TrendingResult> typed = [];

    for (final trending in trendings) {
      final TrendingResult data = TrendingResult(
        id: trending['id'],
        banner: trending['bannerImage'],
        cover: trending['coverImage']['large'],
        genres: trending['genres'],
        rating: trending['averageScore'],
        title: {
          'english': trending['title']['english'],
          'romaji': trending['title']['romaji'],
          'native': trending['title']['native'],
        },
      );
      typed.add(data);
    }

    return typed;
  }

  Future<dynamic> fetchQuery(String query, RequestType? type, {String? token}) async {
    GraphQLClient client;
    client = GraphQLClient(
      link: HttpLink("https://graphql.anilist.co", defaultHeaders: {
        if (token != null) 'Authorization': 'Bearer $token',
        'User-Agent': AppValues.defaultClientUserAgent,
      }),
      cache: GraphQLCache(),
    );

    QueryResult res;

    if (type == RequestType.mutate) {
      final MutationOptions options = MutationOptions(
        document: gql(query),
      );
      res = await client.mutate(options);
    } else {
      final QueryOptions options = QueryOptions(
        document: gql(query),
      );
      res = await client.query(options);
    }

    String _collectMessages(List<GraphQLError> errors) => errors.map((e) => e.message).join(", ");

    int? _extractStatusCode() {
      final ctxCode = res.context.entry<HttpLinkResponseContext>()?.statusCode;
      if (ctxCode != null) return ctxCode;

      final linkEx = res.exception?.linkException;
      if (linkEx is ServerException) {
        if (linkEx.statusCode != null) return linkEx.statusCode;
        final parsed = linkEx.parsedResponse;
        final parsedCtxCode = parsed?.context.entry<HttpLinkResponseContext>()?.statusCode;
        if (parsedCtxCode != null) return parsedCtxCode;
      }
      return null;
    }

    if (res.hasException) {
      final err = res.exception!;
      final statusCode = _extractStatusCode();

      if (err.linkException != null) {
        if (err.linkException is ServerException) {
          final serverErr = err.linkException as ServerException;
          final parsed = serverErr.parsedResponse;
          if (parsed != null) {
            if (parsed.data != null) {
              final partial = parsed.data!;
              if (type == RequestType.media) return partial['Page']?['media'];
              if (type == RequestType.recentlyUpdatedAnime) return partial['Page']?['airingSchedules'];
              return partial;
            }
            if (parsed.errors != null && parsed.errors!.isNotEmpty) {
              throw AnilistApiException("GraphQL error: ${_collectMessages(parsed.errors!)}", statusCode: statusCode);
            }
          }
        }
        throw AnilistApiException("Network error: ${err.linkException.toString()}", statusCode: statusCode);
      }

      if (err.graphqlErrors.isNotEmpty) {
        throw AnilistApiException("GraphQL error: ${_collectMessages(err.graphqlErrors)}", statusCode: statusCode);
      }

      throw AnilistApiException("Unknown error", statusCode: statusCode);
    }

    if (type == null) return res.data;

    if (type == RequestType.mutate) {
      return res.data;
    }

    if (type == RequestType.media) {
      final data = res.data?['Page']['media'];

      return data;
    }
    if (type == RequestType.recentlyUpdatedAnime) {
      final data = res.data?['Page']['airingSchedules'];

      return data;
    }
  }
}
