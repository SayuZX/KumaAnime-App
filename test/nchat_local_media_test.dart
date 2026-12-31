import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/features/nchat/media/local_media.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/services/once_workspace.dart';

void main() {
  const owner = 'alice@example.test';
  const room = 'room/../../restricted';
  const first = '00000000000000000000000000000001';
  const second = '00000000000000000000000000000002';
  const third = '00000000000000000000000000000003';
  const fourth = '00000000000000000000000000000004';
  late Directory support;
  late File source;
  late String checksum;
  late LocalMedia vault;

  Future<LocalMedia> open([String account = owner]) =>
      LocalMedia.open(account, support: support);

  setUp(() async {
    support = await Directory.systemTemp.createTemp('nova-private-media-');
    Hive.init(support.path);
    source = File('${support.path}/extensionless');
    final data = Uint8List(131073)..[131072] = 123;
    checksum = sha256.convert(data).toString();
    await source.writeAsBytes(data, flush: true);
    vault = await open();
  });

  tearDown(() async {
    await Hive.close();
    await support.delete(recursive: true);
  });

  Future<MediaEntry> save({
    LocalMedia? target,
    String id = first,
    String conversation = room,
    File? input,
    String? digest,
    String name = 'note.m4a',
    String message = 'message',
    bool sent = false,
    bool restored = false,
  }) => (target ?? vault).persist(
    room: conversation,
    id: id,
    messageId: message,
    source: input ?? source,
    checksum: digest ?? checksum,
    sent: sent,
    restored: restored,
    metadata: {
      'senderId': 'bob',
      'type': 'audio',
      'fileName': name,
      'mime': 'audio/mp4',
      'duration': 23,
      'width': 56,
      'height': 80,
      'waveform': [1, 2, 7],
      'text': 'a caption',
      'mediaUrl': 'https://example.invalid/private?ticket=never-index-me',
      'key': 'never-index-me',
      'contentKey': 'never-index-me',
      'grant': {'ticket': 'never-index-me'},
      'unexpected': ['never-index-me'],
      'reactions': {
        'star': ['bob'],
      },
    },
  );

  test('a private outbox sweep preserves queued sources for every account', () async {
    final root = Directory('${support.path}/${OnceWorkspace.outbox}');
    Future<File> put(String id, String name) async {
      final dir = await Directory('${root.path}/$id').create(recursive: true);
      return File('${dir.path}/$name').writeAsString('pending');
    }
    final rows = [
      for (final sender in [owner, 'other'])
        {'body': {'senderId': sender}, 'id': 'operation', 'room': room},
    ];
    final queued = [
      for (final sender in [owner, 'other'])
        await put(attachmentId(sender, room, 'operation'), 'source.mp4'),
    ];
    final partial = await put(first, 'source.jpg.partial');
    final orphan = await put(second, 'source.mov');
    final unrelated = await put(second, 'unrelated');
    final legacy = await put('other-directory', 'source.jpg');
    await OnceWorkspace.recoverOutbox(support, rows);
    expect(await partial.exists(), isFalse);
    expect(await orphan.exists(), isFalse);
    for (final file in [...queued, unrelated, legacy]) {
      expect(await file.readAsString(), 'pending');
    }
  });

  test('one-time cleartext cannot enter the vault or alias a normal copy', () async {
    await save();
    for (final sent in [false, true]) {
      await expectLater(
        vault.persist(
          room: room,
          id: second,
          messageId: 'private',
          source: source,
          checksum: checksum,
          sent: sent,
          metadata: const {'type': 'image', 'viewOnce': true},
        ),
        throwsFormatException,
      );
    }
    await Hive.close();
    final reopened = await open();
    expect(await reopened.find(room, second), isNull);
    expect((await reopened.entries()).single.id, first);
  });

  test('verified offline media and metadata survive a Hive restart', () async {
    final row = await save(name: '../../secret/note.m4a');
    expect(row.file.path, startsWith('${support.path}/nchat-media-v1/'));
    expect(row.file.path, isNot(contains(owner)));
    expect(row.file.path, isNot(contains('restricted')));
    expect(row.file.path, endsWith('.m4a'));
    expect(row.metadata['fileName'], 'note.m4a');
    expect(row.metadata['mediaUrl'], mediaReference(first));
    expect(row.metadata['waveform'], [1, 2, 7]);
    expect(row.metadata['duration'], 23);
    expect(row.metadata['width'], 56);
    expect(row.metadata['height'], 80);
    await vault.markBackedUp(first, checksum);
    await source.delete();
    await Hive.close();
    final index =
        await row.file.parent.parent
                .list()
                .where((item) => item.path.endsWith('.hive'))
                .single
            as File;
    expect(
      latin1.decode(await index.readAsBytes()),
      isNot(contains('never-index-me')),
    );
    final fresh = await open();
    final file = await fresh.find(room, first);
    expect((await sha256.bind(file!.openRead()).single).toString(), checksum);
    final current = (await fresh.entries(room: room)).single;
    expect(current.owner, owner);
    expect(current.messageId, 'message');
    expect(current.status, 'delivered');
    expect(current.created, row.created);
    expect(current.lastAccessed.isAfter(row.lastAccessed), isTrue);
    expect(current.metadata, row.metadata);
    expect(current.backedUp, isTrue);
    expect(current.size, 131073);
  });

  test(
    'replays a rename interrupted before index publication, never a partial',
    () async {
      final saved = await save();
      final box = Hive.box<String>(
        'nchat_media_${sha256.convert(utf8.encode(owner))}',
      );
      final record = box.get(first)!;
      await box.put('import', record);
      await box.delete(first);
      await Hive.close();
      vault = await open();
      expect((await vault.find(room, first))!.path, saved.file.path);
      final reopened = Hive.box<String>(
        'nchat_media_${sha256.convert(utf8.encode(owner))}',
      );
      await reopened.put('import', record);
      await reopened.delete(first);
      await saved.file.delete();
      final interrupted = File('${saved.file.parent.parent.path}/import.part');
      await interrupted.writeAsBytes([1, 2]);
      await Hive.close();
      vault = await open();
      expect(await vault.find(room, first), isNull);
      expect(await interrupted.exists(), isFalse);
      expect(await source.exists(), isTrue);
    },
  );

  test(
    'cross-room, cross-owner and conflicting id access fail closed',
    () async {
      final original = await save();
      final bob = await open('bob');
      expect(await bob.find(room, first), isNull);
      expect(await vault.find('another', first), isNull);
      final other = await save(target: bob);
      final sameBytes = await save(id: second, conversation: 'another');
      expect(other.file.path, isNot(original.file.path));
      expect(sameBytes.file.path, isNot(original.file.path));
      expect(await bob.remove(original), isFalse);
      await expectLater(save(conversation: 'another'), throwsFormatException);
      await expectLater(save(message: 'corrupt'), throwsFormatException);
      await expectLater(save(id: '../foreign'), throwsFormatException);
      await expectLater(vault.staging('../../root'), throwsFormatException);
      expect(await vault.remove(original), isTrue);
      expect(await other.file.exists(), isTrue);
      expect(await sameBytes.file.exists(), isTrue);
      expect(await source.exists(), isTrue);
    },
  );

  test(
    'concurrent duplicates share one blob; removal only unlinks selection',
    () async {
      final rows = await Future.wait([
        save(),
        save(target: await open(), id: second, name: 'same.wav'),
      ]);
      expect(rows.first.file.path, rows.last.file.path);
      expect(await rows.first.file.parent.list().length, 1);
      expect(await vault.remove(rows.first), isTrue);
      expect(await vault.find(room, first), isNull);
      expect(await vault.find(room, second), isNotNull);
      await Hive.close();
      final fresh = await open();
      expect((await fresh.missing()).single.id, first);
      expect((await fresh.entries()).single.id, second);
      expect(await fresh.remove(rows.last), isTrue);
      expect(await rows.last.file.exists(), isFalse);
      expect(await fresh.find(room, first), isNull);
      expect(
        (await fresh.missing()).map((row) => row.id),
        unorderedEquals([first, second]),
      );
    },
  );

  test(
    'a false digest never creates an entry or reuses an unrelated valid blob',
    () async {
      final invalid = 'f' * 64;
      await expectLater(save(digest: invalid), throwsFormatException);
      expect(await vault.entries(), isEmpty);
      final valid = await save();
      final altered = await File('${support.path}/different')
          .writeAsBytes(Uint8List(valid.size));
      await expectLater(
        save(id: second, input: altered),
        throwsFormatException,
      );
      await expectLater(save(input: altered), throwsFormatException);
      expect((await vault.entries()).single.id, first);
      expect(await valid.file.readAsBytes(), await source.readAsBytes());
      expect(
        await valid.file.parent.parent.list().any(
          (file) => file.path.endsWith('.part'),
        ),
        isFalse,
      );
    },
  );

  test('same-size corruption is rejected and verified restore preserves newer metadata', () async {
    final row = await save();
    await row.file.writeAsBytes(Uint8List(row.size), flush: true);
    await Hive.close();
    vault = await open();
    expect(await vault.find(room, first), isNull);
    expect((await vault.missing()).single.id, first);
    final saved = await save(restored: true, name: 'old.m4a');
    expect(saved.metadata['fileName'], 'note.m4a');
    expect(saved.created, row.created);
    expect(saved.backedUp, isTrue);
    expect((await vault.find(room, first))!.path, row.file.path);
    expect(await row.file.readAsBytes(), await source.readAsBytes());
    await row.file.writeAsBytes([1]);
    expect(await vault.find(room, first), isNull);
    expect(await vault.entries(), isEmpty);
    expect(await vault.remove(saved), isFalse);
  });

  test(
    'repersisting, deleting a backup or pinning a read prevents stale deletion',
    () async {
      final original = await save();
      await vault.markBackedUp(first, '0' * 64);
      expect((await vault.entries()).single.backedUp, isFalse);
      await vault.syncBackups({first: checksum});
      final confirmed = (await vault.entries()).single;
      expect(confirmed.backedUp, isTrue);
      await vault.syncBackups({});
      expect(await vault.remove(confirmed), isFalse);
      final recent = await save();
      expect(await vault.remove(original), isFalse);
      final pinned = Completer<void>();
      final release = Completer<void>();
      final job = vault.withEntry(recent, (file) async {
        pinned.complete();
        await release.future;
        return file.length();
      });
      await pinned.future;
      expect(await vault.remove(recent), isFalse);
      release.complete();
      expect(await job, recent.size);
      expect(await vault.remove(recent), isTrue);
      await expectLater(
        vault.withEntry(recent, (file) => file.length()),
        throwsStateError,
      );
      await vault.syncBackups({first: checksum});
      expect((await vault.missing()).single.backedUp, isTrue);
    },
  );

  test('pending originals remain private and protected until committed or discarded', () async {
    final outgoing = await save(sent: true, message: '');
    final incoming = await save(id: second, message: '');
    expect((await vault.entries()).single.id, first);
    expect(await vault.find(room, second), isNotNull);
    expect(await vault.remove(outgoing), isFalse);
    expect(await vault.remove(incoming), isFalse);
    await vault.discardPending(first);
    expect(await vault.entry(first), isNull);
    expect(await incoming.file.exists(), isTrue);
    await vault.published(second, 'final');
    await vault.discardPending(second);
    expect((await vault.entries()).single.messageId, 'final');
    await expectLater(vault.published(second, 'wrong'), throwsFormatException);
    expect(await vault.remove((await vault.entries()).single), isTrue);
    expect(await incoming.file.exists(), isFalse);
  });

  test('unpublished peer files acquire their final metadata only after publication', () async {
    await save(message: '');
    expect(await vault.entries(), isEmpty);
    await vault.published(
      first,
      'visible',
      metadata: {
        'fileName': 'voice.m4a',
        'duration': 4,
        'deviceProof': 'not-indexed',
      },
    );
    final entry = (await vault.entries()).single;
    expect(entry.messageId, 'visible');
    expect(entry.metadata['fileName'], 'voice.m4a');
    expect(entry.metadata['duration'], 4);
    expect(entry.metadata.containsKey('deviceProof'), isFalse);
    expect(await entry.file.length(), await source.length());
  });

  test(
    'staging sweep excludes active, durable outbox, fresh and unmanaged files',
    () async {
      final row = await save();
      final active = await vault.staging(first);
      await File('${active.path}/download.part').writeAsString('resume');
      final outbox = await vault.staging(second);
      vault.releaseStaging(second);
      final idle = await vault.staging(third);
      await File('${idle.path}/received').writeAsBytes([1, 2, 3]);
      vault.releaseStaging(third);
      final unowned = await Directory('${active.parent.path}/unmanaged')
          .create();
      await File('${unowned.path}/other').writeAsBytes([1, 2]);
      expect(await vault.stagingBytes(), 9);
      expect(await (await open('bob')).stagingBytes(), 0);
      await vault.clearStaging(first);
      expect(await active.exists(), isTrue);
      expect(await vault.remove(row), isFalse);
      await vault.sweepStaging(protectedIds: {second});
      expect(await idle.exists(), isTrue);
      await vault.sweepStaging(
        protectedIds: {second},
        inactiveFor: Duration.zero,
      );
      expect(await idle.exists(), isFalse);
      expect(await vault.stagingBytes(), 6);
      expect(await active.exists(), isTrue);
      expect(await outbox.exists(), isTrue);
      expect(await unowned.exists(), isTrue);
      await vault.clearStaging(first, finished: true);
      expect(await active.exists(), isFalse);
      expect(await vault.stagingBytes(), 0);
      expect(await vault.remove(row), isTrue);
    },
  );

  test('links cannot redirect a read, import, sweep or removal', () async {
    final row = await save();
    await row.file.delete();
    await Link(row.file.path).create(source.path);
    expect(await vault.find(room, first), isNull);
    expect(await vault.remove(row), isFalse);
    await expectLater(save(), throwsA(isA<FileSystemException>()));
    final active = await vault.staging(first);
    await Link('${active.path}/download.part').create(source.path);
    expect(await vault.stagingBytes(), 0);
    vault.releaseStaging(first);
    await expectLater(
      vault.staging(first),
      throwsA(isA<FileSystemException>()),
    );
    await vault.sweepStaging(protectedIds: {}, inactiveFor: Duration.zero);
    expect(await active.exists(), isTrue);
    await Link('${active.parent.path}/$fourth').create(support.path);
    await expectLater(
      vault.staging(fourth),
      throwsA(isA<FileSystemException>()),
    );
    expect((await sha256.bind(source.openRead()).single).toString(), checksum);
  }, skip: Platform.isWindows);

  test(
    'failed filesystem writes leave the queue, source and prior commit usable',
    () async {
      final row = await save();
      final blocked = Directory('${row.file.parent.parent.path}/import.part');
      await blocked.create();
      await expectLater(
        save(id: second, conversation: 'other'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await vault.find(room, first), isNotNull);
      expect(await vault.entry(second), isNull);
      expect(await source.exists(), isTrue);
      await blocked.delete();
      final other = await save(id: second, conversation: 'other');
      expect(other.file.path, isNot(row.file.path));
      expect(
        (await vault.entries()).map((e) => e.id),
        unorderedEquals([first, second]),
      );
    },
  );
}
