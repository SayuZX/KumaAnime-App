import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show connectPublicMedia, mib;

import 'permission.dart';

const _timeout = Duration(seconds: 25);
final _range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$');

http.Client downloadClient() => IOClient(
  HttpClient()
    ..connectionTimeout = _timeout
    ..autoUncompress = false
    ..userAgent = 'NovaContent/1.0 (https://github.com/SayuZX/KumaAnime-App)'
    ..connectionFactory = connectPublicMedia,
);

String? _validator(Map<String, String> headers) {
  final tag = headers['etag'];
  if (tag != null && tag.startsWith('"') && tag.endsWith('"')) return tag;
  return headers['last-modified'];
}

bool _starts(List<int> data, List<int> bytes, [int from = 0]) {
  if (data.length < from + bytes.length) return false;
  for (var i = 0; i < bytes.length; i++) {
    if (data[i + from] != bytes[i]) return false;
  }
  return true;
}

/// A 200 response can still be a login page, maintenance message or playlist.
bool _matches(String format, List<int> bytes) => switch (format) {
  'webm' => _starts(bytes, const [0x1a, 0x45, 0xdf, 0xa3]),
  'mp4' => _starts(bytes, const [102, 116, 121, 112], 4),
  'image' =>
    _starts(bytes, const [255, 216, 255]) ||
        _starts(bytes, const [137, 80, 78, 71, 13, 10, 26, 10]) ||
        _starts(bytes, const [71, 73, 70, 56]) ||
        _starts(bytes, const [82, 73, 70, 70]) &&
            _starts(bytes, const [87, 69, 66, 80], 8),
  'vtt' =>
    utf8.decode(bytes, allowMalformed: true).trimLeft().startsWith('WEBVTT'),
  'srt' => utf8.decode(bytes, allowMalformed: true).contains('-->'),
  'ssa' || 'ass' =>
    utf8
        .decode(bytes, allowMalformed: true)
        .trimLeft()
        .startsWith('[Script Info]'),
  _ => false,
};

bool _requestPermitted(http.StreamedResponse response) =>
    !response.isRedirect &&
    !(response.headers['cache-control']?.toLowerCase().contains('no-store') ??
        false) &&
    (response.headers['content-encoding'] ?? 'identity') == 'identity';

http.Request _request(String method, Uri uri) => http.Request(method, uri)
  ..followRedirects = false
  ..headers[HttpHeaders.acceptEncodingHeader] = 'identity';

Future<int?> estimateVideo(http.Client client, Uri uri) async {
  try {
    final response = await client.send(_request('HEAD', uri)).timeout(_timeout);
    await response.stream.listen(null).cancel();
    if (response.statusCode == HttpStatus.ok && _requestPermitted(response))
      return response.contentLength;
  } on http.ClientException {
    return null;
  } on IOException {
    return null;
  } on TimeoutException {
    return null;
  }
  return null;
}

/// One partial file per unit. Resume only an unchanged representation; a
/// 200 after Range means the provider chose a full replacement, not a suffix.
class AssetTransfer {
  AssetTransfer(this.client, this.check, this.received);
  final http.Client client;
  final void Function() check;
  final void Function(int bytes) received;

  Future<int> fetch(
    DownloadAsset asset,
    File target, {
    required void Function(int bytes, int? total) progress,
    required Future<int?> Function() available,
  }) async {
    final partial = File('${target.path}.part');
    final tag = File('${target.path}.validator');
    for (final file in [target, partial, tag]) {
      if (await FileSystemEntity.isLink(file.path))
        throw DownloadProblem.storage;
    }
    final request = _request('GET', asset.uri);
    var offset = await partial.exists() ? await partial.length() : 0;
    String? validator;
    if (offset > 0 &&
        (asset.bytes <= 0 || offset < asset.bytes) &&
        await tag.exists()) {
      validator = await tag.readAsString();
      if (validator.isNotEmpty) {
        request.headers['Range'] = 'bytes=$offset-';
        request.headers['If-Range'] = validator;
      }
    }
    check();
    final response = await client.send(request).timeout(_timeout);
    final status = response.statusCode;
    if (!_requestPermitted(response) ||
        status == HttpStatus.forbidden ||
        status == HttpStatus.unauthorized) {
      throw DownloadProblem.rights;
    }
    final current = _validator(response.headers);
    var total = response.contentLength;
    if (status == HttpStatus.ok && response.headers['content-range'] != null)
      throw DownloadProblem.invalid;
    if (status == HttpStatus.partialContent) {
      final match = _range.firstMatch(response.headers['content-range'] ?? '');
      final size = int.tryParse(match?[3] ?? '');
      if (match == null ||
          size == null ||
          validator == null ||
          validator.isEmpty ||
          current != validator ||
          int.tryParse(match[1]!) != offset ||
          int.tryParse(match[2]!) != size - 1 ||
          size <= offset ||
          total != null && total != size - offset) {
        if (await tag.exists()) await tag.delete();
        throw DownloadProblem.invalid;
      }
      total = size;
    } else if (status == HttpStatus.ok) {
      offset = 0;
    } else {
      if (status == HttpStatus.requestedRangeNotSatisfiable &&
          await tag.exists())
        await tag.delete();
      throw DownloadProblem.unavailable;
    }
    final type = response.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    final limit = switch (asset.format) {
      'image' => 48 * mib,
      'mp4' || 'webm' => 0,
      _ => 4 * mib,
    };
    if (type == 'text/html' ||
        type == 'application/json' ||
        total == 0 ||
        (limit > 0 && total != null && total > limit) ||
        (asset.bytes > 0 && total != null && total != asset.bytes)) {
      throw DownloadProblem.invalid;
    }
    total ??= asset.bytes > 0 ? asset.bytes : null;
    if (total != null) {
      final free = await available();
      if (free != null && free < total - offset) throw DownloadProblem.space;
    }
    check();
    final out = await partial.open(
      mode: offset == 0 ? FileMode.write : FileMode.append,
    );
    var bytes = offset;
    try {
      if (offset == 0) await tag.writeAsString(current ?? '', flush: true);
      progress(bytes, total);
      await for (final chunk in response.stream.timeout(_timeout)) {
        check();
        received(chunk.length);
        bytes += chunk.length;
        if ((total != null && bytes > total) || (limit > 0 && bytes > limit))
          throw DownloadProblem.invalid;
        await out.writeFrom(chunk);
        progress(bytes, total);
      }
      if (bytes == 0 || (total != null && bytes != total))
        throw DownloadProblem.unavailable;
      await out.flush();
    } finally {
      await out.close();
    }
    check();
    final input = await partial.open();
    final bool valid;
    try {
      valid = _matches(
        asset.format,
        await input.read(captionFormats.contains(asset.format) ? 2048 : 16),
      );
    } finally {
      await input.close();
    }
    if (!valid) {
      await tag.delete();
      throw DownloadProblem.invalid;
    }
    check();
    await partial.rename(target.path);
    await tag.delete();
    return bytes;
  }
}
