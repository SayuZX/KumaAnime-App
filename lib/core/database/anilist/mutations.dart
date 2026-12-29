import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/secureStorage.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/types.dart';

class AnilistMutations extends DatabaseMutation {
  /// Do not reset progress or move an existing entry back to Planning.
  Future<bool> addToPlanning(int id, String token) async {
    final api = Anilist();
    final result = await api.fetchQuery(
      'query { Media(id: $id, type: ANIME) { mediaListEntry { id } } }',
      null,
      token: token,
    );
    final media = result?['Media'];
    if (media is! Map || !media.containsKey('mediaListEntry')) {
      throw const AnilistApiException('Missing media list status');
    }
    if (media['mediaListEntry'] != null) return false;
    final saved = await api.fetchQuery(
      'mutation { SaveMediaListEntry(mediaId: $id, status: PLANNING) { mediaId status } }',
      RequestType.mutate,
      token: token,
    );
    final entry = saved?['SaveMediaListEntry'];
    if (entry?['mediaId'] != id ||
        entry?['status'] != MediaStatus.PLANNING.name) {
      throw const AnilistApiException('Unconfirmed list entry');
    }
    return true;
  }

  @override
  Future<AnilistMutationResult> mutateAnimeList({
    required int id,
    int? score,
    MediaStatus? status,
    int? progress,
    MediaStatus? previousStatus,
  }) async {
    final query =
        '''
      mutation {
        SaveMediaListEntry(mediaId: $id, status: ${status?.name ?? MediaStatus.CURRENT.name}, progress: ${progress ?? 0}) {
          status
          progress
        }
      }
    ''';
    final res = await Anilist().fetchQuery(
      query,
      RequestType.mutate,
      token: await getSecureVal(SecureStorageKey.anilistToken),
    );
    return AnilistMutationResult(
      status: res?['SaveMediaListEntry']?['status'],
      progress: res?['SaveMediaListEntry']?['progress'],
    );
  }

  @override
  Future<DatabaseMutationResult?> deleteAnimeEntry({required int id}) async {
    final query =
        '''
      mutation {
        DeleteMediaListEntry(id: $id) {
          deleted
        }
      }
    ''';
    final res = await Anilist().fetchQuery(
      query,
      RequestType.mutate,
      token: await getSecureVal(SecureStorageKey.anilistToken),
    );
    return AnilistMutationResult(
      status: res['deleted'].toString(),
      progress: 0,
    );
  }
}
