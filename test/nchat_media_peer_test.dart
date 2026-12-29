import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:kumaanime/features/nchat/media/peer_deadline.dart';
import 'package:kumaanime/features/nchat/media/peer_frames.dart';

void main() {
  group('ordered peer ciphertext stream', () {
    late Directory directory;
    late File source, destination;
    late PeerFrames sender, receiver;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('nova-peer-');
      source = File('${directory.path}/encrypted');
      destination = File('${directory.path}/received');
      sender = PeerFrames(PeerDeadline(() => true)..connected(), sending: true);
      receiver = PeerFrames(PeerDeadline(() => true)..connected(), sending: false);
    });
    tearDown(() async {
      sender.deadline.stop();
      receiver.deadline.stop();
      await directory.delete(recursive: true);
    });

    test('backpressure holds the next window and confirmation waits for durable receipt', () async {
      const windowBytes = PeerFrames.window * PeerFrames.frameBytes;
      final plain = Uint8List(windowBytes + 7)..fillRange(0, windowBytes, 0xf1);
      final algorithm = Chacha20.poly1305Aead();
      final key = await algorithm.newSecretKey();
      final sealed = await algorithm.encrypt(plain, secretKey: key);
      await source.writeAsBytes(sealed.cipherText);
      final credit = Completer<void>();
      final stored = Completer<void>();
      final verified = Completer<void>();
      final grant = Completer<void>();
      var sentBytes = 0;
      var notified = false;
      var completed = false;
      final upload = sender.transmit(source, (frame) async {
        expect(frame.isBinary, isTrue);
        expect(frame.binary.length, lessThanOrEqualTo(PeerFrames.frameBytes));
        sentBytes += frame.binary.length;
        receiver.add(frame);
      }, (_) {}).then((_) => completed = true);
      final download = receiver.receive(destination, plain.length, (control) async {
        if (control.text.startsWith('next:')) {
          credit.complete();
          await grant.future;
        }
        if (control.text == 'stored') notified = true;
        sender.add(control);
      }, null, () async {
        final box = SecretBox(await destination.readAsBytes(), nonce: sealed.nonce, mac: sealed.mac);
        final opened = await algorithm.decrypt(box, secretKey: key);
        expect(opened, orderedEquals(plain));
        verified.complete();
        await stored.future;
      });
      await credit.future;
      expect(sentBytes, windowBytes);
      expect(await destination.length(), windowBytes);
      grant.complete();
      await verified.future;
      expect(completed, isFalse);
      expect(notified, isFalse);
      stored.complete();
      await download;
      await upload;
      expect(sentBytes, plain.length);
      expect(completed, isTrue);
      expect(notified, isTrue);
    });

    test('incorrect trailing size never reaches the persistence callback', () async {
      var persisted = false;
      final download = receiver.receive(destination, 5, (_) async {
        receiver.add(RTCDataChannelMessage.fromBinary(Uint8List(4)));
      }, null, () async => persisted = true);
      await expectLater(download, throwsFormatException);
      expect(persisted, isFalse);
      expect(await destination.length(), 0);
    });

    test('failed local commit must not emit a stored notification', () async {
      final controls = <String>[];
      final download = receiver.receive(destination, 5, (message) async {
        controls.add(message.text);
        receiver.add(RTCDataChannelMessage.fromBinary(Uint8List(5)));
      }, null, () async => throw const FileSystemException('no space'));
      await expectLater(download, throwsA(isA<FileSystemException>()));
      expect(controls, ['ready:5']);
    });

    test('a closed channel interrupts pending IO without accepting partial media', () async {
      const windowBytes = PeerFrames.window * PeerFrames.frameBytes;
      final frame = RTCDataChannelMessage.fromBinary(Uint8List(PeerFrames.frameBytes));
      final download = receiver.receive(destination, windowBytes + 1, (control) async {
        if (control.text.startsWith('ready:')) {
          for (var i = 0; i < PeerFrames.window; i++) {
            receiver.add(frame);
          }
        } else {
          receiver.disconnected();
        }
      }, null, () async => fail('accepted truncated media'));
      await expectLater(download, throwsStateError);
      expect(await destination.length(), windowBytes);
    });

    test('oversized, non-binary and over-window input terminate the attempt', () async {
      for (final invalid in [
        RTCDataChannelMessage.fromBinary(Uint8List(PeerFrames.frameBytes + 1)),
        RTCDataChannelMessage('not ciphertext'),
        RTCDataChannelMessage.fromBinary(Uint8List(0)),
      ]) {
        final attempt = PeerFrames(PeerDeadline(() => true), sending: false);
        final file = File('${directory.path}/frame-${invalid.isBinary}-${invalid.isBinary ? invalid.binary.length : 0}');
        final incoming = attempt.receive(file, PeerFrames.frameBytes,
            (_) async => attempt.add(invalid), null, () async => fail('invalid frame stored'));
        await expectLater(incoming, throwsStateError);
        expect(await file.length(), 0);
      }
      final frame = RTCDataChannelMessage.fromBinary(Uint8List(PeerFrames.frameBytes));
      final incoming = receiver.receive(destination, (PeerFrames.window + 1) * PeerFrames.frameBytes, (_) async {
        for (var i = 0; i <= PeerFrames.window; i++) {
          receiver.add(frame);
        }
      }, null, () async => fail('ungranted window stored'));
      await expectLater(incoming, throwsStateError);
      expect(await destination.length(), 0);
    });

    test('revocation during commit cannot report success on a stale session', () async {
      final controls = <String>[];
      final download = receiver.receive(destination, 4, (control) async {
        controls.add(control.text);
        receiver.add(RTCDataChannelMessage.fromBinary(Uint8List(4)));
      }, null, () async {
        receiver.deadline.stop();
      });
      await expectLater(download, throwsStateError);
      expect(controls, ['ready:4']);
    });

    test('a stale or mismatched grant leaks no ciphertext to a receiver', () async {
      await source.writeAsBytes(Uint8List(7));
      sender.add(RTCDataChannelMessage('ready:8'));
      await expectLater(sender.transmit(source, (_) async => fail('unexpected send'), (_) {}),
          throwsFormatException);
      expect(sender.transferred, 0);
    });
  });

  test('server state and the single eligible device receipt must both agree', () {
    for (final state in ['ready', 'published', 'delivered']) {
      expect(peerReceipt({'state': state, 'total': 1, 'delivered': 1}), isTrue);
      expect(peerReceipt({'state': state, 'total': 1, 'delivered': 0}), isFalse);
      expect(peerReceipt({'state': state, 'total': 2, 'delivered': 1}), isFalse);
    }
    for (final state in ['direct', 'uploading', 'cancelled', 'expired']) {
      expect(peerReceipt({'state': state, 'total': 1, 'delivered': 1}), isFalse);
    }
  });

  testWidgets('a stalled native handshake releases fallback within twelve seconds', (tester) async {
    final attempt = PeerDeadline(() => true);
    final operation = Completer<void>();
    final result = expectLater(attempt.wait(() => operation.future), throwsStateError);
    await tester.pump(const Duration(milliseconds: 11999));
    expect(attempt.active, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(attempt.active, isFalse);
    await result;
    operation.completeError(StateError('late signal'));
    await tester.pump();
  });

  testWidgets('a stalled window cannot consume the later confirmation budget', (tester) async {
    final attempt = PeerDeadline(() => true)..connected();
    await tester.pump(const Duration(seconds: 9));
    attempt.advanced();
    await tester.pump(const Duration(seconds: 2));
    expect(attempt.active, isTrue);
    await tester.pump(const Duration(seconds: 8));
    expect(attempt.active, isFalse);
  });

  testWidgets('an absent server receipt expires even with a live socket', (tester) async {
    final attempt = PeerDeadline(() => true)..connected()..confirming();
    final result = expectLater(attempt.wait(() => Completer<void>().future), throwsStateError);
    await tester.pump(const Duration(seconds: 20));
    await result;
    expect(attempt.active, isFalse);
  });

  testWidgets('an account switch interrupts a blocked send before the stall timeout', (tester) async {
    var current = true;
    final attempt = PeerDeadline(() => current)..connected();
    final result = expectLater(attempt.wait(() => Completer<void>().future), throwsStateError);
    current = false;
    await tester.pump(const Duration(milliseconds: 200));
    await result;
    expect(attempt.active, isFalse);
  });
}
