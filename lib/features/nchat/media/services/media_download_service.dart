import 'dart:io';

/// A legacy HTTPS response may replace a partial or finish its exact suffix.
/// The encrypted transport uses independently authenticated chunks instead.
class MediaDownloadResponse {
  const MediaDownloadResponse._(this.offset, this.total, this.validator);

  final int offset;
  final int total;
  final String? validator;

  static final _range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$');
  static final _strong = RegExp(r'^"[\x21\x23-\x7e\x80-\xff]*"$');

  static bool resumable(String? tag) => tag != null && _strong.hasMatch(tag);

  factory MediaDownloadResponse.validate({
    required int status,
    required int offset,
    required int contentLength,
    required int expected,
    String? range,
    String? encoding,
    String? etag,
    String? validator,
    int? previousTotal,
  }) {
    if (encoding != null && encoding.toLowerCase() != 'identity') {
      throw const HttpException('Encoded media response');
    }
    int total;
    if (status == HttpStatus.ok) {
      if (range != null) throw const HttpException('Unexpected range');
      offset = 0;
      total = expected > 0 ? expected : contentLength;
      validator = resumable(etag) ? etag : null;
    } else if (status == HttpStatus.partialContent) {
      final match = _range.firstMatch(range ?? '');
      if (match == null || int.tryParse(match[1]!) != offset) {
        throw const HttpException('Invalid range');
      }
      total = int.tryParse(match[3]!) ?? -1;
      if (offset >= total ||
          int.tryParse(match[2]!) != total - 1 ||
          expected > 0 && expected != total ||
          offset > 0 &&
              (!resumable(validator) ||
                  etag != null && etag != validator ||
                  previousTotal != null && total != previousTotal)) {
        throw const HttpException('Inconsistent media range');
      }
      // A successful If-Range response can omit its representation headers.
      if (offset == 0) validator = resumable(etag) ? etag : null;
    } else {
      throw HttpException('HTTP $status');
    }
    if (total == 0 || contentLength >= 0 && contentLength != total - offset) {
      throw const HttpException('Invalid media length');
    }
    return MediaDownloadResponse._(offset, total, validator);
  }

  void checkLength(int received, {required bool complete}) {
    if (total >= 0 && received > total ||
        complete && (received <= offset || total >= 0 && received != total)) {
      throw const HttpException('Incomplete media');
    }
  }
}
