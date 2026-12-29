part of 'encryption.dart';

typedef _Worker = Future<Map<String, dynamic>> Function(File, SendPort);

// Only the job and the progress send port cross the isolate boundary. Callers'
// callbacks may capture a widget, open socket, or other unsendable state.
Future<Map<String, dynamic>> _run(_Worker job, File output, SendPort port) =>
    Isolate.run(() => job(output, port), debugName: 'nchat.media.cipher');

Future<Map<String, dynamic>> _transform(
  File source,
  File destination,
  _Worker job,
  bool Function() active,
  void Function(double) progress,
) async {
  _checkActive(active);
  if (await destination.exists() &&
      await FileSystemEntity.identical(source.path, destination.path)) {
    throw ArgumentError('Media output must be a separate file');
  }
  final staging = await destination.parent.createTemp('.crypto-');
  final output = File('${staging.path}${Platform.pathSeparator}payload');
  final updates = ReceivePort();
  (Object, StackTrace)? callbackError;
  updates.listen((message) {
    final (double fraction, SendPort reply) = message as (double, SendPort);
    var proceed = false;
    try {
      if (active()) {
        progress(fraction);
        proceed = active();
      }
    } catch (error, trace) {
      callbackError = (error, trace);
    } finally {
      reply.send(proceed);
    }
  });
  try {
    final result = await _run(job, output, updates.sendPort);
    _checkActive(active);
    progress(1);
    _checkActive(active);
    await output.rename(destination.path);
    return result;
  } on StateError {
    final failure = callbackError;
    if (failure != null) Error.throwWithStackTrace(failure.$1, failure.$2);
    rethrow;
  } finally {
    updates.close();
    if (await staging.exists()) await staging.delete(recursive: true);
  }
}

// Backpressure keeps at most one outstanding progress message, and guarantees
// that a pause on the UI isolate takes effect before processing another chunk.
final class _Progress {
  _Progress(this.port);
  final SendPort port;
  final _replies = ReceivePort();
  late final _iterator = StreamIterator(_replies);

  Future<void> check(double fraction) async {
    port.send((fraction, _replies.sendPort));
    if (!await _iterator.moveNext() || _iterator.current != true) {
      throw StateError('cancelled');
    }
  }

  void close() => _replies.close();
}

Future<Map<String, dynamic>> _seal(
  File source,
  File output,
  SendPort port,
  MediaIdentity sender,
  List<Map<String, dynamic>> devices, {
  required String id,
  required String room,
  required String owner,
  required String type,
  required int chunkSize,
}) async {
  if (devices.isEmpty) _invalid();
  final transfer = _Transfer(
    id: id,
    room: room,
    sender: owner,
    senderDevice: sender.device,
    type: type,
    size: await source.length(),
    chunkSize: chunkSize,
  );
  final key = SecretKeyData.random(length: 32);
  final progress = _Progress(port);
  try {
    final (checksum, digest) = await _stream(
      source,
      output,
      transfer,
      key,
      progress,
      encrypt: true,
    );
    final recipients = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final recipient in devices) {
      if (!seen.add(_text(recipient['device']))) _invalid();
      if (recipients.length % 8 == 0) {
        await progress.check(.95 + .05 * recipients.length / devices.length);
      }
      recipients.add(
        _Envelope.seal(transfer, sender, recipient, key, checksum, digest),
      );
    }
    return {
      'size': transfer.size,
      'chunkSize': transfer.chunkSize,
      'digest': digest,
      'checksum': checksum.toString(),
      'devices': recipients,
    };
  } finally {
    progress.close();
    key.destroy();
  }
}

Future<Map<String, dynamic>> _open(
  File source,
  File output,
  SendPort port,
  Map<String, dynamic> grant,
  String owner,
  MediaIdentity recipient,
) async {
  final envelope = _Envelope.open(grant, owner, recipient);
  final progress = _Progress(port);
  final key = SecretKeyData(envelope.key);
  try {
    final (checksum, digest) = await _stream(
      source,
      output,
      envelope.transfer,
      key,
      progress,
      encrypt: false,
    );
    if (checksum != envelope.checksum || digest != envelope.digest) _invalid();
    return {'checksum': checksum.toString()};
  } finally {
    progress.close();
    key.destroy();
    envelope.destroy();
  }
}

final class _HashResult implements Sink<Digest> {
  late final Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

Future<(Digest, String)> _stream(
  File source,
  File output,
  _Transfer transfer,
  SecretKeyData key,
  _Progress progress, {
  required bool encrypt,
}) async {
  const overhead = 24 + 16;
  final cipher = Xchacha20.poly1305Aead();
  final size = transfer.size;
  final chunks = 1 + (size - 1) ~/ transfer.chunkSize;
  final plain = _HashResult();
  final encrypted = _HashResult();
  final checksum = sha256.startChunkedConversion(plain);
  final digest = sha256.startChunkedConversion(encrypted);
  final input = await source.open();
  try {
    if (await input.length() != (encrypt ? size : size + chunks * overhead)) {
      _invalid();
    }
    final writer = await output.open(mode: FileMode.write);
    try {
      final buffer = Uint8List(
        min(transfer.chunkSize, size) + (encrypt ? 0 : overhead),
      );
      var offset = 0;
      for (var index = 0; index < chunks; index++) {
        await progress.check((encrypt ? .95 : 1) * offset / size);
        final length = min(transfer.chunkSize, size - offset);
        final count = length + (encrypt ? 0 : overhead);
        if (await input.readInto(buffer, 0, count) != count) _invalid();
        final bytes = Uint8List.sublistView(buffer, 0, count);
        final aad = transfer.aad(index);
        if (encrypt) {
          checksum.add(bytes);
          final box = await cipher.encrypt(bytes, secretKey: key, aad: aad);
          final frame = box.concatenation();
          digest.add(frame);
          await writer.writeFrom(frame);
        } else {
          digest.add(bytes);
          final box = SecretBox.fromConcatenation(
            bytes,
            nonceLength: 24,
            macLength: 16,
            copy: false,
          );
          final clear = await cipher.decrypt(box, secretKey: key, aad: aad);
          checksum.add(clear);
          await writer.writeFrom(clear);
        }
        offset += length;
      }
      if (await input.readByte() != -1) _invalid();
      await writer.flush();
    } on SecretBoxAuthenticationError {
      _invalid();
    } finally {
      await writer.close();
    }
  } finally {
    await input.close();
    checksum.close();
    digest.close();
  }
  return (plain.value, encrypted.value.toString());
}
