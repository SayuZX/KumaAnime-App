import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/backup/archive.dart';
import 'package:kumaanime/features/nchat/backup/codec.dart';
import 'package:kumaanime/features/nchat/backup/drive.dart';
import 'package:mime/mime.dart';

/// A local Drive wire-protocol fixture. It stores actual encrypted bytes on
/// disk and calculates response checksums from those files, not the request.
class _DiskDrive {
  _DiskDrive(this.root, this.server);
  final Directory root;
  final HttpServer server;
  final names = <String, String>{};
  final errors = <Object>[];
  int uploads = 0, next = 0, quota = 100 * 1024 * 1024;
  bool rejectNext = false, corruptStage = false, revoked = false;
  File file(String id) => File('${root.path}/$id');
  int get heads => names.values.where((name) => name.endsWith('.v')).length;
  Future<Map<String, String>> meta(String id) async => {
    'id': id,
    'name': names[id]!,
    'size': '${await file(id).length()}',
    'sha256Checksum': (await sha256.bind(file(id).openRead()).single)
        .toString(),
  };

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    final query = request.uri.queryParameters;
    final path = request.uri.path;
    final id = request.uri.pathSegments.last;
    try {
      final bearer = request.headers.value('Authorization');
      if (revoked ||
          rejectNext ||
          (bearer != 'Bearer local' && bearer != 'Bearer renewed')) {
        rejectNext = false;
        response.statusCode = 401;
        return;
      }
      switch ((request.method, path)) {
        case ('GET', '/drive/v3/about'):
          expect(query['fields'], 'storageQuota');
          response.write(
            jsonEncode({
              'storageQuota': {'usage': '7', 'limit': '$quota'},
            }),
          );
        case ('GET', '/drive/v3/files'):
          expect(query['spaces'], 'appDataFolder');
          final prefix = RegExp(r"name contains '([0-9a-f]{64}\.)'")
              .firstMatch(query['q']!)!
              .group(1)!;
          final ids = names.keys
              .where((id) => names[id]!.startsWith(prefix))
              .toList();
          final offset = int.parse(query['pageToken'] ?? '0');
          final page = ids.skip(offset).take(2);
          response.write(
            jsonEncode({
              'files': await Future.wait(page.map(meta)),
              if (offset + 2 < ids.length) 'nextPageToken': '${offset + 2}',
            }),
          );
        case ('POST', '/upload/drive/v3/files'):
          expect(query['uploadType'], 'multipart');
          final type = request.headers.contentType!;
          expect(type.mimeType, 'multipart/related');
          final key = 'd${next++}';
          var part = 0;
          final parser = MimeMultipartTransformer(type.parameters['boundary']!);
          await for (final data in parser.bind(request)) {
            if (++part == 1) {
              final body = jsonDecode(await utf8.decoder.bind(data).join());
              expect(body['parents'], ['appDataFolder']);
              names[key] = body['name'];
              if (names[key]!.contains('.b.')) uploads++;
            } else {
              await data.pipe(file(key).openWrite());
            }
          }
          expect(part, 2);
          response.write(jsonEncode(await meta(key)));
          if (corruptStage && names[key]!.endsWith('.s'))
            await file(key).writeAsBytes([0]);
        case ('GET', _) when query['alt'] == 'media':
          await response.addStream(file(id).openRead());
        case ('PATCH', _):
          expect(names[id], endsWith('.s'));
          final body = jsonDecode(await utf8.decoder.bind(request).join());
          names[id] = body['name'];
          response.write(jsonEncode(await meta(id)));
        case ('DELETE', _):
          await file(id).delete();
          names.remove(id);
          response.statusCode = 204;
        default:
          throw StateError('Unexpected request: ${request.method} $path');
      }
    } on Object catch (error) {
      errors.add(error);
      response.statusCode = 500;
    } finally {
      await response.close();
    }
  }
}

void main() {
  late Directory root;
  late _DiskDrive server;
  late BackupDrive drive;
  late String recovery;
  late BackupKey key;
  var pause = false;
  var renewals = 0;

  BackupDrive connect({String owner = 'nova-a', String google = 'google-a'}) =>
      BackupDrive(
        owner: owner,
        googleId: google,
        endpoint: Uri.parse('http://127.0.0.1:${server.server.port}'),
        check: () async {
          if (pause) throw const BackupFailure(BackupIssue.paused);
        },
        token: (renew) async {
          if (renew) renewals++;
          return renew ? 'renewed' : 'local';
        },
      );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('nova-backup-');
    server = _DiskDrive(
      root,
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    server.server.listen(server.handle);
    pause = false;
    renewals = 0;
    drive = connect();
    recovery = await BackupKey.generate();
    key = await BackupKey.unlock(drive.scope, recovery);
  });

  tearDown(() async {
    drive.close();
    key.destroy();
    await server.server.close(force: true);
    await root.delete(recursive: true);
    expect(server.errors, isEmpty);
  });

  Matcher fails(BackupIssue issue) =>
      throwsA(isA<BackupFailure>().having((e) => e.issue, 'issue', issue));

  test('restore on a new device, incremental pages, sharing, and account-scoped deletion', () async {
    server.rejectNext = true;
    final archive = await BackupArchive.open(drive, key);
    expect(renewals, 1);
    expect(archive.available, server.quota - 7);
    final content = await File('${root.path}/original')
        .writeAsString('private attachment contents');
    final file = await archive.storeFile(content);
    final chat = await archive.storePage([
      {'text': 'private chat', 'id': 'msg'},
    ]);
    final items = [
      BackupItem(BackupKind.chat, 'room', '0', chat),
      BackupItem(
        BackupKind.attachment,
        'room',
        'a' * 32,
        file,
        message: 'msg',
        created: 1,
      ),
    ];
    await archive.commit(items);
    final uploaded = server.uploads;
    for (final entry in server.names.entries) {
      final raw = latin1.decode(await server.file(entry.key).readAsBytes());
      for (final secret in [
        'private',
        'nova-a',
        'google-a',
        'room',
        recovery,
        file.digest,
      ]) {
        expect(raw, isNot(contains(secret)));
        expect(entry.value, isNot(contains(secret)));
      }
    }
    final other = connect(owner: 'nova-b');
    final switched = connect(google: 'google-b');
    addTearDown(other.close);
    addTearDown(switched.close);
    expect(await other.list(), isEmpty);
    expect(await switched.list(), isEmpty);
    await BackupArchive.deleteAll(other);
    expect(server.heads, 1);
    final wrong = await BackupKey.unlock(
      drive.scope,
      await BackupKey.generate(),
    );
    addTearDown(wrong.destroy);
    await expectLater(
      BackupArchive.open(drive, wrong),
      fails(BackupIssue.locked),
    );
    drive.close();
    key.destroy();
    drive = connect();
    key = await BackupKey.unlock(drive.scope, recovery);
    final current = await BackupArchive.open(drive, key);
    final first = current.versions.single;
    expect(first.rooms, 1);
    expect(first.media, 1);
    expect(await decodePage(await current.bytes(first.items.first.file)), [
      {'text': 'private chat', 'id': 'msg'},
    ]);
    final restored = File('${root.path}/restored');
    await current.download(first.items.last.file, restored);
    expect(await restored.readAsString(), 'private attachment contents');
    expect(
      (await current.storeFile(restored)).blocks.single.id,
      file.blocks.single.id,
    );
    await current.commit(items);
    expect(
      server.uploads,
      uploaded,
      reason: 'identical media, pages and index are reused',
    );
    expect(server.heads, 2);
    await current.remove(first);
    expect(server.heads, 1);
    expect(await current.bytes(file), await restored.readAsBytes());
    await BackupArchive.deleteAll(drive);
    expect(server.names, isEmpty);
    expect(await content.readAsString(), 'private attachment contents');
  });

  test('revoked Drive consent stops after one renewal and preserves the published version', () async {
    final archive = await BackupArchive.open(drive, key);
    final page = await archive.storePage([
      {'id': 'prior', 'text': 'offline'},
    ]);
    await archive.commit([BackupItem(BackupKind.chat, 'room', '0', page)]);
    final original = Map.of(server.names);
    server.revoked = true;
    await expectLater(drive.list(), fails(BackupIssue.auth));
    expect(renewals, 1);
    expect(server.names, original);
    server.revoked = false;
    final restored = await BackupArchive.open(drive, key);
    expect(
      await decodePage(
        await restored.bytes(restored.versions.single.items.single.file),
      ),
      [
        {'id': 'prior', 'text': 'offline'},
      ],
    );
  });
  test(
    'incomplete and damaged generations cannot displace a good snapshot',
    () async {
      final archive = await BackupArchive.open(drive, key);
      final original = await archive.storePage(['first']);
      final first = await archive.commit([
        BackupItem(BackupKind.chat, 'room', '0', original),
      ]);
      final changed = await archive.storePage(['revision']);
      final items = [BackupItem(BackupKind.chat, 'room', '0', changed)];
      server.corruptStage = true;
      await expectLater(archive.commit(items), fails(BackupIssue.corrupt));
      expect(server.heads, 1);
      server.corruptStage = false;
      await archive.commit(items);
      final corrupted = server.file(changed.blocks.single.id);
      final bytes = await corrupted.readAsBytes();
      bytes.first ^= 1;
      await corrupted.writeAsBytes(bytes);
      final damaged = File('${root.path}/damaged');
      await expectLater(
        archive.download(changed, damaged),
        fails(BackupIssue.corrupt),
      );
      expect(await damaged.exists(), isFalse);
      final recovered = await BackupArchive.open(drive, key);
      expect(recovered.damaged, 1);
      expect(recovered.versions.single.head.id, first.head.id);
      expect(await decodePage(await recovered.bytes(original)), ['first']);
    },
  );

  test('interrupted multi-block upload resumes with validated orphan and rejects insufficient quota', () async {
    final source = File('${root.path}/video');
    final bytes = Uint8List(BackupKey.blockSize + 1000)..last = 43;
    await source.writeAsBytes(bytes);
    final archive = await BackupArchive.open(drive, key);
    await expectLater(
      archive.storeFile(source, progress: (_) => pause = true),
      fails(BackupIssue.paused),
    );
    expect(server.uploads, 1);
    expect(server.heads, 0);
    pause = false;
    final resumed = await BackupArchive.open(drive, key);
    final file = await resumed.storeFile(source);
    expect(server.uploads, 2);
    final target = File('${root.path}/complete');
    await resumed.download(file, target);
    expect(await fileChecksum(target), checksum(bytes));
    server.quota = 8;
    final full = await BackupArchive.open(drive, key);
    await expectLater(full.storePage(['no room']), fails(BackupIssue.quota));
    expect(server.heads, 0);
  });
}
