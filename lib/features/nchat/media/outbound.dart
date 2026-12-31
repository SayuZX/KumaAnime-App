part of 'coordinator.dart';

/// The immutable ciphertext and its exact recipient envelopes survive retries.
/// Never reseal accepted offsets with a different key after a restart.
class _Outgoing {
  _Outgoing(
    this.api,
    this.vault,
    this.room,
    this.id,
    this.dir,
    this.active,
    this.phase,
    this.progress,
  );
  final MediaGateway api;
  final LocalMedia vault;
  final String room, id;
  final Directory dir;
  final bool Function() active;
  final ValueChanged<TransferPhase> phase;
  final ValueChanged<double?> progress;
  late final _cipher = File('${dir.path}/upload.bin');
  late final _plan = File('${dir.path}/upload.json');

  Future<String> send(
    ChatMessage message,
    File source,
    bool original,
    _Data limits,
  ) async {
    _check(active);
    final type = message.type.name;
    final viewOnce = message.extras['viewOnce'] == true;
    final forward = message.extras['mediaForward'];
    if (forward != null) {
      if (limits['mediaForward'] != true) {
        throw const NovaMemberException(
          'failed-precondition',
          'media_forward_unavailable',
        );
      }
      if (forward is! Map ||
          viewOnce ||
          !const {'image', 'video', 'gif'}.contains(type)) {
        throw _invalid;
      }
    }
    if (viewOnce) {
      if (limits['viewOnce'] != true) {
        throw const NovaMemberException(
          'failed-precondition',
          'view_once_unavailable',
        );
      }
      if (!const {'image', 'video', 'gif'}.contains(type) ||
          message.text.isNotEmpty ||
          message.isForwarded ||
          message.extras['albumId'] != null) {
        throw _invalid;
      }
    }
    final owner = api.owner;
    final chunkSize = _positive(limits, 'chunkSize');
    final maxBytes = _positive(limits, 'maxBytes');
    final devices = await MediaIdentity.load(owner);
    final reference = mediaReference(id);
    final checkpoint = await _plan.exists();
    final stored = await vault.entry(id);
    if (stored != null) {
      if (viewOnce ||
          stored.room != room ||
          !stored.sent ||
          stored.metadata['clientMessageId'] != message.id)
        throw _invalid;
      if (stored.messageId.isNotEmpty) {
        await vault.clearStaging(id, finished: true);
        phase(TransferPhase.sent);
        return stored.messageId;
      }
    }
    _Data plan;
    if (checkpoint) {
      plan = jsonDecode(await _plan.readAsString()) as _Data;
      if ((plan['viewOnce'] == true) != viewOnce ||
          plan['device'] != devices.device ||
          plan['id'] != id ||
          plan['room'] != room ||
          plan['clientMessageId'] != message.id)
        throw _invalid;
    } else {
      phase(TransferPhase.preparing);
      final recipients = await api.call('recipients', {'room': room});
      final roster = (recipients['devices'] as List).cast<_Data>();
      final targets = viewOnce
          ? roster.where((target) => target['uid'] != owner).toList()
          : roster;
      if (recipients['missing'] != 0 || targets.isEmpty)
        throw const NovaMemberException('unavailable', 'waiting_keys');
      _check(active);
      final metadata = <String, dynamic>{...message.extras};
      final prior = stored?.file;
      final scratch = viewOnce ? await OnceWorkspace.create() : null;
      late final _Data sealed;
      late final int size;
      try {
        File prepared;
        if (prior == null) {
          if (!await source.exists())
            throw const NovaMemberException('not-found', 'file_missing');
          final bytes = await source.length();
          if (bytes == 0) throw _invalid;
          if (original && bytes > maxBytes)
            throw const NovaMemberException('invalid-argument', 'too-large');
          if (!original && (type == 'image' || type == 'video'))
            phase(TransferPhase.compressing);
          prepared = await MediaPreparation.prepare(
            source,
            scratch ?? dir,
            message,
            original: original,
            room: room,
            metadata: metadata,
            active: active,
          );
        } else {
          prepared = prior;
          final entry = stored!;
          for (final field in [
            'mime',
            'fileName',
            'fileSize',
            'duration',
            'width',
            'height',
            'mediaQuality',
          ]) {
            if (entry.metadata[field] != null)
              metadata[field] = entry.metadata[field];
          }
        }
        size = await prepared.length();
        if (size <= 0 || size > maxBytes)
          throw const NovaMemberException('invalid-argument', 'too-large');
        final persist = prior == null && !viewOnce;
        await _space(_wireSize(size, chunkSize) + (persist ? size : 0));
        _check(active);
        phase(TransferPhase.encrypting);
        if (await _cipher.exists()) await _cipher.delete();
        sealed = await MediaCipher.seal(
          prepared,
          _cipher,
          chunkSize: chunkSize,
          id: id,
          room: room,
          owner: owner,
          type: type,
          devices: targets,
          active: active,
          progress: progress,
        );
        _check(active);
        if (persist) {
          await vault.persist(
            room: room,
            id: id,
            messageId: '',
            source: prepared,
            metadata: {
              ...message.toMap(),
              ...metadata,
              'mediaUrl': reference,
              'clientMessageId': message.id,
            },
            checksum: sealed['checksum'] as String,
            sent: true,
          );
          if (prepared.path != source.path &&
              prepared.parent.path == dir.path &&
              await prepared.exists())
            await prepared.delete();
        }
      } finally {
        if (scratch != null) await OnceWorkspace.remove(scratch);
      }
      final direct =
          !viewOnce &&
          forward == null &&
          recipients['kind'] == 'direct' &&
          targets.length == 1 &&
          targets.single['online'] == true &&
          targets.single['uid'] != owner &&
          size <= (limits['peerBytes'] as int? ?? 0);
      plan = {
        'device': devices.device,
        'id': id,
        'room': room,
        'type': type,
        'clientMessageId': message.id,
        'size': size,
        'chunkSize': chunkSize,
        'digest': sealed['digest'],
        'devices': sealed['devices'],
        'direct': direct,
        if (viewOnce) 'viewOnce': true,
        'mediaQuality': metadata['mediaQuality'],
        'mime': metadata['mime'],
        'metadata': viewOnce
            ? {
                for (final field in [
                  'fileSize',
                  'duration',
                  'width',
                  'height',
                  'mime',
                  'mediaQuality',
                ])
                  if (metadata[field] != null) field: metadata[field],
              }
            : metadata,
      };
      final pending = File('${_plan.path}.new');
      await pending.writeAsString(jsonEncode(plan), flush: true);
      await pending.rename(_plan.path);
    }
    _check(active);
    final metadata = plan['metadata'] as _Data;
    final begin = Map<String, dynamic>.from(plan)
      ..remove('device')
      ..remove('metadata');
    final size = _positive(plan, 'size');
    final chunk = _positive(plan, 'chunkSize');
    final wire = _wireSize(size, chunk);
    _Data result;
    try {
      result = await api.call('begin', begin);
      if (viewOnce &&
          (result['viewOnce'] != true || result['state'] == 'direct')) {
        throw const NovaMemberException(
          'failed-precondition',
          'view_once_unavailable',
        );
      }
    } on NovaMemberException catch (e) {
      if (e.message == 'recipients_changed') {
        await _plan.delete();
        throw const NovaMemberException('aborted', 'recipients_changed');
      }
      rethrow;
    }
    _check(active);
    phase(TransferPhase.uploading);
    progress(0);
    if (result['state'] == 'direct') {
      if (!checkpoint && await _cipher.length() == wire) {
        final peer = MediaPeer(api, limits['iceServers'] as List? ?? const []);
        final received = await peer.send(
          id,
          _cipher,
          active: active,
          progress: progress,
        );
        _check(active);
        if (received) result = {'state': 'ready'};
      }
      if (result['state'] == 'direct')
        result = await api.call('fallback', {'id': id});
    }
    if (result['state'] == 'uploading') {
      if (!await _cipher.exists() || await _cipher.length() != wire)
        throw _invalid;
      final count = (size + chunk - 1) ~/ chunk;
      final first = result['next'];
      if (first is! int || first < 0 || first > count) throw _invalid;
      final input = await _cipher.open();
      try {
        await input.setPosition(first * (chunk + _overhead));
        progress(first / count);
        for (var i = first; i < count; i++) {
          _check(active);
          final length = math.min(chunk, size - i * chunk) + _overhead;
          final bytes = await input.read(length);
          if (bytes.length != length) throw _invalid;
          await api.put(id, i, bytes, sha256.convert(bytes).toString());
          progress((i + 1) / count);
        }
      } finally {
        await input.close();
      }
      _check(active);
      result = await api.call('complete', {'id': id});
    }
    _check(active);
    if (!const {'ready', 'published', 'delivered'}.contains(result['state'])) {
      if (result['state'] == 'expired') throw _expired;
      throw const NovaMemberException('unavailable', 'media_unconfirmed');
    }
    final payload = <String, dynamic>{
      'type': type,
      'mediaUrl': reference,
      'text': message.text,
      if (viewOnce) 'viewOnce': true,
      if (forward != null) 'mediaForward': forward,
      for (final field in [
        if (!viewOnce) 'fileName',
        'fileSize',
        'duration',
        'waveform',
        'width',
        'height',
        'subtype',
        'albumId',
        'mediaQuality',
        'mime',
      ])
        if (metadata[field] != null) field: metadata[field],
      if (message.replyToId.isNotEmpty) ...{
        'replyToId': message.replyToId,
        'replyPreview': message.replyPreview,
        if (metadata['replySenderName'] != null)
          'replySenderName': metadata['replySenderName'],
      },
    };
    phase(TransferPhase.queued);
    final msgId = await api.publish(room, message.id, payload);
    // A private upload has no durable MediaEntry. Keep its immutable plan
    // until RoomDelivery removes the pending operation, so a process death
    // here reuses the accepted ciphertext rather than resealing a new key.
    if (!viewOnce) {
      await vault.published(id, msgId);
      await vault.clearStaging(id, finished: true);
    }
    phase(TransferPhase.sent);
    progress(1);
    return msgId;
  }
}
