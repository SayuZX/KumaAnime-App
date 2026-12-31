part of 'coordinator.dart';

extension OnceDelivery on MediaCoordinator {
  Future<File> stageOnce(
    String owner,
    String room,
    ChatMessage message,
    Directory workspace, {
    required bool Function() allowed,
    required ValueChanged<double> progress,
  }) => _slots.run(() async {
    final id = mediaIdOf(message.mediaUrl);
    if (id == null ||
        room.isEmpty ||
        message.senderId == owner ||
        message.extras['viewOnce'] != true ||
        !const {
          MessageType.image,
          MessageType.video,
          MessageType.gif,
        }.contains(message.type)) {
      throw _invalid;
    }
    final api = MediaGateway(owner);
    bool active() =>
        api.current &&
        allowed() &&
        !message.deleted &&
        !message.isHiddenFor(owner);
    _check(active);
    final transfer = _Incoming(
      api,
      await LocalMedia.open(owner),
      room,
      id,
      workspace,
      active,
      progress,
    );
    try {
      return await transfer.openOnce(message);
    } on StateError catch (error) {
      if (error.message == 'cancelled') throw _cancelled;
      rethrow;
    } on FormatException {
      throw _invalid;
    }
  });
}

Future<String> _wireDigest(String path) async =>
    (await sha256.bind(File(path).openRead()).single).toString();

class _Incoming {
  _Incoming(
    this.api,
    this.vault,
    this.room,
    this.id,
    this.dir,
    this.active,
    this.progress,
  );
  final MediaGateway api;
  final LocalMedia vault;
  final String room, id;
  final Directory dir;
  final bool Function() active;
  final ValueChanged<double> progress;
  late final _cipher = File('${dir.path}/download.part');
  late final _plain = File('${dir.path}/verified.tmp');

  Future<_Data> _grant(ChatMessage message) async {
    final once = message.extras['viewOnce'] == true;
    _Data grant;
    try {
      grant = await api.call('grant', {'id': id, if (once) 'viewOnce': true});
    } on NovaMemberException catch (error) {
      if (error.code == 'permission-denied') {
        final state = await api.call('status', {'id': id});
        if (state['available'] == false) throw _expired;
      }
      rethrow;
    }
    if ((grant['viewOnce'] == true) != once ||
        grant['room'] != room ||
        grant['id'] != id ||
        grant['type'] != message.type.name ||
        grant['sender'] != message.senderId ||
        grant['messageId'] != message.id)
      throw _invalid;
    return grant;
  }

  Future<File> openOnce(ChatMessage message) async {
    _check(active);
    final grant = await _grant(message);
    final size = _positive(grant, 'size');
    final chunk = _positive(grant, 'chunkSize');
    if (grant['state'] != 'published' ||
        grant['box'] != null ||
        size > 0x1fffffffffffff ||
        chunk > 4194304) {
      throw _invalid;
    }
    await _space(size + _wireSize(size, chunk));
    await _download(message, grant, size, chunk);
    _check(active);
    // Never consume on a truncated or corrupt download. The gateway withholds
    // both the expected digest and the device envelope until this request.
    final digest = await compute(_wireDigest, _cipher.path);
    _check(active);
    final key = await api.call('consume', {
      'id': id,
      'room': room,
      'messageId': message.id,
      'digest': digest,
    });
    _check(active);
    final extension = switch (grant['mime']) {
      'video/mp4' => 'mp4',
      'video/quicktime' => 'mov',
      'video/x-matroska' => 'mkv',
      'video/webm' => 'webm',
      'video/3gpp' => '3gp',
      'image/jpeg' => 'jpg',
      'image/png' => 'png',
      'image/gif' => 'gif',
      'image/webp' => 'webp',
      _ => 'bin',
    };
    final output = File('${dir.path}/presentation.$extension');
    await MediaCipher.open(
      _cipher,
      output,
      {
        ...grant,
        'digest': digest,
        'box': key['box'],
        'senderKey': key['senderKey'],
      },
      owner: api.owner,
      active: active,
      progress: (value) => progress(.88 + .12 * value),
    );
    await _cipher.delete();
    _check(active);
    return output;
  }

  Future<File> run(ChatMessage message, bool direct) async {
    final owner = api.owner;
    final existing = await vault.entry(id);
    if (existing != null) {
      if (!_matchesOriginal(existing, room, message) ||
          existing.messageId != message.id &&
              !(direct && !existing.sent && existing.messageId.isEmpty))
        throw _invalid;
      return existing.file;
    }
    _check(active);
    final grant = await _grant(message);
    final size = _positive(grant, 'size');
    final chunk = _positive(grant, 'chunkSize');
    final expected = nchatFileSizeOf(message);
    if (chunk > 4194304 ||
        size > 0x1fffffffffffff ||
        expected > 0 && size != expected)
      throw _invalid;
    final wire = _wireSize(size, chunk);
    final existingBytes = await _cipher.exists() ? await _cipher.length() : 0;
    await _space(2 * size + wire - math.min(existingBytes, wire));
    _check(active);
    File? original;
    Future<void> persistAndAck() async {
      _check(active);
      if (await _plain.exists()) await _plain.delete();
      try {
        final checksum = await MediaCipher.open(
          _cipher,
          _plain,
          grant,
          owner: owner,
          active: active,
          progress: (v) => progress(.88 + .1 * v),
        );
        _check(active);
        final box = await appBox();
        final key = _transferKey('ack', owner, id);
        await box.putAll({
          key: {'room': room, 'digest': grant['digest'], 'checksum': checksum},
          if (direct) _transferKey('visibility', owner, id): message.id,
        });
        await box.flush();
        _check(active);
        final entry = await vault.persist(
          room: room,
          id: id,
          messageId: direct ? '' : message.id,
          source: _plain,
          metadata: {
            ...message.toMap(),
            'fileSize': size,
            if (grant['mime'] != null) 'mime': grant['mime'],
            if (grant['mediaQuality'] != null)
              'mediaQuality': grant['mediaQuality'],
          },
          checksum: checksum,
          sent: false,
        );
        original = entry.file;
        _check(active);
        final receipt = await MediaCipher.receipt(owner, grant);
        _check(active);
        try {
          final ack = await api.call('ack', {'id': id, 'receipt': receipt});
          if (!const {
            'ready',
            'published',
            'delivered',
          }.contains(ack['state'])) {
            throw _invalid;
          }
          await box.delete(key);
        } on NovaMemberException catch (failure) {
          // A published file is playable once durably verified. Reconcile
          // the persisted receipt later; direct offers still require an ACK.
          if (direct ||
              !const {
                'unavailable',
                'deadline-exceeded',
                'resource-exhausted',
              }.contains(failure.code)) {
            rethrow;
          }
          _check(active);
        }
        progress(1);
      } on FormatException {
        if (await _cipher.exists()) await _cipher.delete();
        rethrow;
      } finally {
        if (await _plain.exists()) await _plain.delete();
      }
    }

    if (direct && grant['state'] == 'direct') {
      if (await _cipher.exists()) await _cipher.delete();
      final policy = await MediaCoordinator.instance.policy(owner);
      final peer = MediaPeer(api, policy['iceServers'] as List? ?? const []);
      final received = await peer.receive(
        id,
        _cipher,
        bytes: wire,
        active: active,
        progress: (v) => progress(.88 * v),
        persistAndAck: persistAndAck,
      );
      if (!received) {
        if (await _cipher.exists()) await _cipher.delete();
        _check(active);
        throw const NovaMemberException('unavailable', 'peer_interrupted');
      }
    } else {
      await _download(message, grant, size, chunk);
      await persistAndAck();
    }
    await vault.clearStaging(id, finished: true);
    return original!;
  }

  String _ticket(_Data grant) {
    final value = grant['ticket'];
    if (value is! String || value.isEmpty) throw _invalid;
    return value;
  }

  Future<void> _download(
    ChatMessage message,
    _Data grant,
    int size,
    int chunk,
  ) async {
    final stride = chunk + _overhead;
    final wire = _wireSize(size, chunk);
    final count = (size + chunk - 1) ~/ chunk;
    var ticket = _ticket(grant);
    if (await FileSystemEntity.isLink(_cipher.path)) throw _invalid;
    final sink = await _cipher.open(mode: FileMode.append);
    try {
      final length = await sink.length();
      final first = length == wire
          ? count
          : length > wire
          ? 0
          : length ~/ stride;
      final offset = math.min(wire, first * stride);
      if (length != offset) await sink.truncate(offset);
      await sink.setPosition(offset);
      progress(.88 * offset / wire);
      for (var i = first; i < count; i++) {
        _check(active);
        Uint8List bytes;
        try {
          bytes = await api.get(id, i, ticket);
        } on NovaMemberException catch (error) {
          if (error.message != 'media_ticket_expired' &&
              error.code != 'unauthenticated') {
            rethrow;
          }
          _check(active);
          final renew = await _grant(message);
          if (renew['digest'] != grant['digest'] ||
              renew['size'] != size ||
              renew['chunkSize'] != chunk) {
            throw _invalid;
          }
          ticket = _ticket(renew);
          _check(active);
          bytes = await api.get(id, i, ticket);
        }
        _check(active);
        if (bytes.length != math.min(stride, wire - i * stride)) throw _invalid;
        await sink.writeFrom(bytes);
        progress(.88 * (i + 1) / count);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }
}
