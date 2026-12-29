import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/media/encryption.dart';
import 'package:pinenacl/x25519.dart' show Base16Encoder;

const _id = '0123456789abcdef0123456789abcdef';
const _room = 'group:book|club';
const _chunk = 257;

void main() {
  late Directory folder;
  late File source, encrypted, destination;
  late MediaIdentity alice, bob, carol;
  final bytes = Uint8List.fromList(List.generate(777, (n) => (n * 17) % 256));
  final invalid = throwsA(isA<FormatException>());
  final cancelled = throwsA(
    isA<StateError>().having((e) => e.message, 'reason', 'cancelled'),
  );

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    alice = await MediaIdentity.load('alice');
    bob = await MediaIdentity.load('bob');
    carol = await MediaIdentity.load('carol');
  });

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('nchat.crypto.');
    source = await File('${folder.path}/source').writeAsBytes(bytes);
    encrypted = File('${folder.path}/encrypted');
    destination = File('${folder.path}/destination');
  });
  tearDown(() => folder.delete(recursive: true));

  Map<String, dynamic> device(String uid, MediaIdentity identity) => {
    'uid': uid,
    'publicKey': identity.publicKey,
    'device': identity.device,
  };

  Future<Map<String, dynamic>> seal({
    int chunk = _chunk,
    List<Map<String, dynamic>>? devices,
    bool Function()? active,
    void Function(double)? progress,
  }) => MediaCipher.seal(
    source,
    encrypted,
    chunkSize: chunk,
    id: _id,
    room: _room,
    owner: 'alice',
    type: 'file',
    devices: devices ?? [device('bob', bob), device('carol', carol)],
    active: active ?? () => true,
    progress: progress ?? (_) {},
  );

  Map<String, dynamic> grant(Map<String, dynamic> result, [int index = 0]) => {
    'id': _id,
    'room': _room,
    'type': 'file',
    'sender': 'alice',
    'senderKey': alice.publicKey,
    'chunkSize': result['chunkSize'],
    'size': result['size'],
    'digest': result['digest'],
    'box': result['devices'][index]['box'],
  };

  Future<String> open(
    Map<String, dynamic> grant, {
    String owner = 'bob',
    bool Function()? active,
    void Function(double)? progress,
  }) => MediaCipher.open(
    encrypted,
    destination,
    grant,
    owner: owner,
    active: active ?? () => true,
    progress: progress ?? (_) {},
  );

  test('concurrent initialization persists a distinct device and proof per account', () async {
    final loaded = await Future.wait(
      List.generate(8, (_) => MediaIdentity.load('dave')),
    );
    final dave = loaded.first;
    expect(loaded.map((identity) => identity.device).toSet(), {dave.device});
    expect(
      dave.device,
      sha256.convert(base64Decode(dave.publicKey)).toString(),
    );
    expect(dave.proof, matches(RegExp(r'^[a-f0-9]{64}$')));
    final other = await MediaIdentity.load('eve');
    expect(other.device, isNot(dave.device));
    expect(other.proof, isNot(dave.proof));
    final restored = await MediaIdentity.load('dave');
    expect(restored.device, dave.device);
    expect(restored.proof, dave.proof);
    await expectLater(MediaIdentity.load('  '), throwsArgumentError);
  });

  test(
    'a mixed tail round-trips for both devices; receipts verify independently',
    () async {
      final port = ReceivePort();
      addTearDown(port.close);
      final fractions = <double>[];
      final result = await seal(
        progress: (value) {
          // UI callbacks may close over unsendable resources.
          port.sendPort.send(value);
          fractions.add(value);
        },
      );
      expect(fractions, orderedEquals(fractions.toList()..sort()));
      expect(fractions.last, 1);
      final ciphertext = await encrypted.readAsBytes();
      expect(ciphertext.length, bytes.length + 4 * 40);
      expect(result['digest'], sha256.convert(ciphertext).toString());
      expect(result['checksum'], sha256.convert(bytes).toString());
      final devices = result['devices'] as List;
      final receipts = <String>{};
      for (var i = 0; i < devices.length; i++) {
        final recipient = devices[i] as Map;
        final owner = recipient['uid'] as String;
        expect(
          recipient.keys,
          unorderedEquals(['uid', 'device', 'box', 'receiptHash']),
        );
        final access = grant(result, i);
        expect(await open(access, owner: owner), result['checksum']);
        expect(await destination.readAsBytes(), bytes);
        final receipt = await MediaCipher.receipt(owner, access);
        expect(receipts.add(receipt), isTrue);
        final raw = Base16Encoder.instance.decode(receipt);
        expect(raw, hasLength(32));
        expect(sha256.convert(raw).toString(), recipient['receiptHash']);
        expect(jsonEncode(result), isNot(contains(receipt)));
      }
      expect(receipts, hasLength(2));
    },
  );

  test(
    'exact-size chunks have no empty tail and re-encryption is fresh',
    () async {
      final first = await seal(chunk: 259);
      final data = await encrypted.readAsBytes();
      expect(data.length, 3 * (259 + 40));
      expect(data.sublist(0, 24), isNot(equals(data.sublist(299, 323))));
      final second = await seal(chunk: 259);
      expect(second['digest'], isNot(first['digest']));
      expect(second['devices'][0]['box'], isNot(first['devices'][0]['box']));
      await expectLater(open(grant(first)), invalid);
      expect(await destination.exists(), isFalse);
      expect(await open(grant(second)), second['checksum']);
      expect(await destination.readAsBytes(), bytes);
    },
  );

  test('invalid chunk bounds, absent recipients, empty and missing sources fail closed', () async {
    await expectLater(seal(chunk: 0), invalid);
    await expectLater(seal(chunk: 4194305), invalid);
    await expectLater(seal(devices: []), invalid);
    await source.writeAsBytes([]);
    await expectLater(seal(), invalid);
    await source.delete();
    await expectLater(seal(), throwsA(isA<FileSystemException>()));
    expect(await folder.list().isEmpty, isTrue);
  });

  test(
    'recipient public keys, device fingerprints and accounts must match',
    () async {
      final mismatched = device('bob', bob)..['publicKey'] = carol.publicKey;
      final zero = Uint8List(32);
      await expectLater(seal(devices: [mismatched]), invalid);
      await expectLater(seal(devices: [device('alice', alice)]), invalid);
      await expectLater(
        seal(devices: [device('bob', bob), device('carol', bob)]),
        invalid,
      );
      await expectLater(
        seal(
          devices: [
            {
              'uid': 'bob',
              'device': sha256.convert(zero).toString(),
              'publicKey': base64Encode(zero),
            },
          ],
        ),
        invalid,
      );
      expect(await encrypted.exists(), isFalse);
      final misaddressed = grant(await seal(devices: [device('carol', bob)]));
      await expectLater(open(misaddressed), invalid);
      await expectLater(MediaCipher.receipt('bob', misaddressed), invalid);
      final valid = grant(await seal());
      await expectLater(open(valid, owner: 'carol'), invalid);
      await expectLater(MediaCipher.receipt('carol', valid), invalid);
      expect(await destination.exists(), isFalse);
    },
  );

  test(
    'substituted grants and damaged envelopes release neither file nor receipt',
    () async {
      final result = await seal();
      final valid = grant(result);
      final altered = base64Decode(valid['box']);
      altered[40] ^= 1;
      for (final change in <String, dynamic>{
        'id': 'f123456789abcdef0123456789abcdef',
        'sender': 'mallory',
        'senderKey': carol.publicKey,
        'type': 'audio',
        'room': 'group:elsewhere',
        'size': bytes.length - 1,
        'chunkSize': _chunk + 1,
        'digest': sha256.convert(bytes).toString(),
        'box': base64Encode(altered),
      }.entries) {
        final substituted = {...valid, change.key: change.value};
        await expectLater(
          MediaCipher.receipt('bob', substituted),
          invalid,
          reason: change.key,
        );
        await expectLater(open(substituted), invalid, reason: change.key);
      }
      await expectLater(open({...valid, 'box': null}), invalid);
      await expectLater(
        open({...valid, 'box': grant(result, 1)['box']}),
        invalid,
      );
      expect(await destination.exists(), isFalse);
    },
  );

  test('reordered, corrupt, short, extended or missing frames never replace a good file', () async {
    final access = grant(await seal());
    final ciphertext = await encrypted.readAsBytes();
    const stride = _chunk + 40;
    final prior = [7, 8, 9];
    await destination.writeAsBytes(prior);
    final damaged = Uint8List.fromList(ciphertext);
    damaged[damaged.length - 1] ^= 1;
    for (final changed in [
      [
        ...ciphertext.sublist(stride, 2 * stride),
        ...ciphertext.sublist(0, stride),
        ...ciphertext.sublist(2 * stride),
      ],
      damaged,
      ciphertext.sublist(0, ciphertext.length - 1),
      [...ciphertext, 0],
      <int>[],
    ]) {
      await encrypted.writeAsBytes(changed);
      await expectLater(open(access), invalid);
      expect(await destination.readAsBytes(), prior);
    }
    await encrypted.delete();
    await expectLater(open(access), throwsA(isA<FileSystemException>()));
    expect(await destination.readAsBytes(), prior);
    expect(
      await folder.list().where((file) => file is Directory).isEmpty,
      isTrue,
    );
  });

  test('mid-stream pause stops encryption or decryption and removes temporary data', () async {
    var active = true;
    void pause(double fraction) {
      if (fraction > 0) active = false;
    }

    await expectLater(seal(active: () => active, progress: pause), cancelled);
    expect(await encrypted.exists(), isFalse);
    active = true;
    final access = grant(await seal());
    await expectLater(
      open(access, active: () => active, progress: pause),
      cancelled,
    );
    expect(await destination.exists(), isFalse);
    expect(
      await folder.list().where((file) => file is Directory).isEmpty,
      isTrue,
    );
    expect(await open(access), sha256.convert(bytes).toString());
  });
}
