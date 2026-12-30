import '../content.dart';

extension DramaDetail on ContentItem {
  bool get isDrama =>
      kind == ContentKind.series &&
      data['collections'] is List &&
      (data['collections'] as List).contains('asian-drama');
}

const removedCodes = {'not-found', 'permission-denied'};
const _temporary = {
  'unavailable',
  'deadline-exceeded',
  'resource-exhausted',
  'failed-precondition',
};

Future<ContentItem> fetchDetail(
  ContentRepository repository,
  String id,
  List<ContentData> alternatives, {
  required Future<void> cancellation,
  bool refresh = false,
}) async {
  final candidates = {
    id,
    for (final provider in alternatives)
      if (provider['id'] case final String other when other.isNotEmpty) other,
  };
  ContentFailure? failure;
  for (final candidate in candidates) {
    try {
      final result = await repository.detail(
        candidate,
        abortTrigger: cancellation,
        refresh: refresh,
      );
      if (result.id != candidate)
        throw const ContentFailure('invalid_response');
      return result;
    } on ContentFailure catch (error) {
      if (!_temporary.contains(error.code)) rethrow;
      failure ??= error;
    }
  }
  throw failure!;
}
