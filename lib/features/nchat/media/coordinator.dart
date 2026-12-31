import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

import 'encryption.dart';
import 'gateway.dart';
import 'local_media.dart';
import 'peer.dart';
import 'preparation.dart';
import 'reference.dart';
import 'services/once_workspace.dart';

part 'inbound.dart';
part 'outbound.dart';

enum TransferPhase {
  preparing,
  compressing,
  encrypting,
  queued,
  uploading,
  sent,
  downloading,
  delivered,
  read,
  paused,
  failed,
  cancelled,
  expired,
}

typedef _Data = Map<String, dynamic>;
typedef _Key = (String, String);
const _cancelled = NovaMemberException('cancelled', 'transfer_cancelled');
const _invalid = NovaMemberException('data-loss', 'invalid_media');
const _expired = NovaMemberException('not-found', 'media_expired');
const _overhead = 40;

int _positive(_Data row, String field) {
  final value = row[field];
  if (value is! int || value <= 0) throw _invalid;
  return value;
}

int _wireSize(int size, int chunk) =>
    size + _overhead * ((size + chunk - 1) ~/ chunk);
void _check(bool Function() allowed) {
  if (!allowed()) throw _cancelled;
}

bool _blocked(ChatMessage message, String owner) =>
    message.extras['viewOnce'] == true ||
    message.deleted ||
    message.isHiddenFor(owner);

bool _matchesOriginal(MediaEntry entry, String room, ChatMessage message) {
  final expected = nchatFileSizeOf(message);
  return entry.room == room &&
      entry.metadata['senderId'] == message.senderId &&
      entry.metadata['type'] == message.type.name &&
      (expected <= 0 || expected == entry.size);
}

Future<void> _space(int bytes) async {
  final free = await NChatUsage.instance.availableSpace();
  if (free != null && free < bytes + 8 * 1024 * 1024)
    throw const NovaMemberException('resource-exhausted', 'storage');
}

/// Each unit of work holds a slot through its final write and acknowledgement.
/// Network progress is scoped to a single attachment, never to the room.
class MediaCoordinator {
  MediaCoordinator._();
  static final instance = MediaCoordinator._();
  final _active = <_Key, Future<File>>{};
  final _sending = <_Key, Future<String>>{};
  final _slots = _Pool();
  final _offers = _Pool()..limit = 1;
  void Function(String room, ChatMessage message, File file)? onPeerCommitted;
  final _visibility = <_Key, Future<bool>>{};
  void reset() {
    _policy.clear();
    MediaGateway.reset();
  }

  final _cancelledDownloads = <_Key>{};
  final _policy = <String, ({DateTime until, Future<_Data> result})>{};

  Future<_Data> policy(String owner, {bool refresh = false}) async {
    final gateway = MediaGateway(owner);
    final existing = _policy[owner];
    if (!refresh && existing != null && existing.until.isAfter(DateTime.now()))
      return existing.result;
    final response = gateway.call('policy');
    _policy.clear();
    _policy[owner] = (
      until: DateTime.now().add(const Duration(minutes: 5)),
      result: response,
    );
    try {
      final limits = await response;
      if (_positive(limits, 'chunkSize') > 4194304) throw _invalid;
      _slots.limit = _positive(limits, 'maxParallel').clamp(1, 4);
      return limits;
    } on Object {
      if (identical(_policy[owner]?.result, response)) _policy.remove(owner);
      rethrow;
    }
  }

  Future<String> send({
    required String room,
    required ChatMessage message,
    required File source,
    required bool original,
    required bool Function() active,
    required ValueChanged<TransferPhase> phase,
    required ValueChanged<double?> progress,
  }) {
    final owner = message.senderId;
    final id = attachmentId(owner, room, message.id);
    final key = (owner, id);
    return _sending.putIfAbsent(
      key,
      () => _slots
          .run(() async {
            final api = MediaGateway(owner);
            bool allowed() => active() && api.current;
            _check(allowed);
            final vault = await LocalMedia.open(owner);
            final directory = await vault.staging(id);
            try {
              return await _Outgoing(
                api,
                vault,
                room,
                id,
                directory,
                allowed,
                phase,
                progress,
              ).send(message, source, original, await policy(owner));
            } on StateError catch (error) {
              if (error.message == 'cancelled') throw _cancelled;
              rethrow;
            } on FormatException {
              throw _invalid;
            } finally {
              vault.releaseStaging(id);
            }
          })
          .whenComplete(() {
            _sending.remove(key);
          }),
    );
  }

  Future<void> discard(String owner, String room, String operation) async {
    final id = attachmentId(owner, room, operation);
    final pending = _sending[(owner, id)];
    if (pending != null)
      await pending.then<void>((_) {}, onError: (Object _) {});
    final vault = await LocalMedia.open(owner);
    await vault.clearStaging(id);
    await vault.discardPending(id);
    final box = await appBox();
    final key = _transferKey('cancel', owner, id);
    await box.put(key, id);
    await box.flush();
    await reconcile(owner);
  }

  Future<File?> local(String owner, String room, ChatMessage message) async {
    final id = mediaIdOf(message.mediaUrl);
    if (id == null || _blocked(message, owner)) return null;
    final vault = await LocalMedia.open(owner);
    final entry = await vault.entry(id);
    if (entry == null || !_matchesOriginal(entry, room, message)) return null;
    if (entry.messageId.isEmpty) {
      if (message.extras['state'] == 'direct') return null;
      final operation = message.extras['clientMessageId'];
      if (operation is! String ||
          operation != entry.metadata['clientMessageId'] ||
          message.id !=
              'client_${sha256.convert(utf8.encode('${message.senderId}\u0000$operation'))}')
        return null;
      if (!await _reveal(vault, entry, message.id)) return null;
      return vault.find(room, id);
    }
    // entry() already checked the file stamp and checksum. Looking up a
    // bubble must not enqueue a second verification and Hive write.
    return entry.messageId == message.id ? entry.file : null;
  }

  Future<bool> _reveal(LocalMedia vault, MediaEntry entry, String messageId) {
    final key = (entry.owner, entry.id);
    return _visibility.putIfAbsent(key, () async {
      try {
        final api = MediaGateway(entry.owner);
        final state = await api.call('status', {'id': entry.id});
        if (state['messageId'] != messageId) {
          if (!entry.sent &&
              const {'expired', 'cancelled'}.contains(state['state'])) {
            await vault.discardPending(entry.id);
          }
          return false;
        }
        final ref = NovaStore.instance
            .collection('chats')
            .doc(entry.room)
            .collection('messages')
            .doc(messageId);
        final data = (await ref.get(serverOnly: true)).data();
        if (!api.current || data == null) return false;
        final row = ChatMessage.fromMap(data, messageId);
        if (_blocked(row, entry.owner) ||
            !_matchesOriginal(entry, entry.room, row) ||
            mediaIdOf(row.mediaUrl) != entry.id)
          return false;
        await vault.published(entry.id, messageId, metadata: row.toMap());
        if (!entry.sent && api.current)
          onPeerCommitted?.call(entry.room, row, entry.file);
        return true;
      } finally {
        _visibility.remove(key);
      }
    });
  }

  Future<File> receive(
    String owner,
    String room,
    ChatMessage message, {
    required bool Function() allowed,
    required ValueChanged<double> progress,
  }) => _receive(owner, room, message, allowed, progress, false);

  Future<File> acceptOffer(
    String owner,
    String room,
    ChatMessage message, {
    required bool Function() allowed,
    required ValueChanged<double> progress,
  }) => _receive(owner, room, message, allowed, progress, true);

  Future<File> _receive(
    String owner,
    String room,
    ChatMessage message,
    bool Function() allowed,
    ValueChanged<double> progress,
    bool direct,
  ) {
    final id = mediaIdOf(message.mediaUrl);
    if (id == null || room.isEmpty || _blocked(message, owner)) throw _invalid;
    final key = (owner, id);
    final running = _active[key];
    if (running != null) {
      // A second room or message cannot inherit a running transfer's grant,
      // particularly a direct offer still awaiting publication.
      return running.then((_) async {
        _check(allowed);
        final verified = await local(owner, room, message);
        _check(allowed);
        if (verified == null) throw _invalid;
        return verified;
      });
    }
    return _active.putIfAbsent(
      key,
      () => (direct ? _offers : _slots)
          .run(() async {
            final api = MediaGateway(owner);
            bool valid() =>
                allowed() &&
                api.current &&
                !_cancelledDownloads.contains(key) &&
                !message.isExpired;
            _check(valid);
            final vault = await LocalMedia.open(owner);
            final directory = await vault.staging(id);
            try {
              return await _Incoming(
                api,
                vault,
                room,
                id,
                directory,
                valid,
                progress,
              ).run(message, direct);
            } on StateError catch (error) {
              if (error.message == 'cancelled') throw _cancelled;
              rethrow;
            } on FormatException {
              throw _invalid;
            } finally {
              vault.releaseStaging(id);
            }
          })
          .whenComplete(() {
            _active.remove(key);
            _cancelledDownloads.remove(key);
          }),
    );
  }

  Future<void> cancelDownload(String owner, String id) async {
    final key = (owner, id);
    final current = _active[key];
    if (current != null) {
      _cancelledDownloads.add(key);
      await current.then<void>((_) {}, onError: (Object _) {});
    }
    if (_active.containsKey(key) || _sending.containsKey(key)) return;
    final vault = await LocalMedia.open(owner);
    if (_active.containsKey(key) || _sending.containsKey(key)) return;
    // The same ID can still own a durable outbox plan after a restart. Only
    // remove the two inbound artifacts, never upload.json or its ciphertext.
    final directory = await vault.staging(id);
    try {
      for (final name in const ['download.part', 'verified.tmp']) {
        final file = File('${directory.path}/$name');
        if (await file.exists()) await file.delete();
      }
    } finally {
      vault.releaseStaging(id);
    }
  }

  Future<bool> available(String owner, String id) async =>
      (await MediaGateway(owner).call('status', {'id': id}))['available'] ==
      true;

  Future<void> requestResend(
    String owner,
    String room,
    ChatMessage message,
  ) async {
    final id = mediaIdOf(message.mediaUrl);
    if (id == null || _blocked(message, owner) || room.isEmpty) throw _invalid;
    await MediaGateway(owner).call('resend', {'id': id});
  }

  /// Only committed originals can generate receipts. The ledger survives an
  /// interrupted response, app termination and process restarts, never a login change.
  Future<void> reconcile(String owner) async {
    final api = MediaGateway(owner);
    final box = await appBox();
    final vault = await LocalMedia.open(owner);
    for (final action in ['ack', 'cancel', 'visibility']) {
      final prefix = _transferKey(action, owner, '');
      for (final key
          in box.keys
              .whereType<String>()
              .where((key) => key.startsWith(prefix))
              .toList()) {
        if (!api.current) return;
        final id = key.substring(prefix.length);
        final value = box.get(key);
        if (value == null ||
            _active.containsKey((owner, id)) ||
            _sending.containsKey((owner, id)))
          continue;
        try {
          if (action == 'cancel') {
            await api.call(action, {'id': id});
          } else if (action == 'visibility') {
            final entry = await vault.entry(id);
            if (entry != null &&
                entry.messageId.isEmpty &&
                !await _reveal(vault, entry, value as String))
              continue;
          } else {
            final row = Map<String, dynamic>.from(value as Map);
            final entry = await vault.entry(id);
            if (entry == null) {
              await box.delete(key);
              continue;
            }
            if (entry.room != row['room'] || entry.checksum != row['checksum'])
              throw _invalid;
            final state = await api.call('status', {'id': id});
            if (state['delivered'] != 1) {
              final grant = await api.call('grant', {'id': id});
              if (grant['room'] != row['room'] ||
                  grant['digest'] != row['digest'])
                throw _invalid;
              final receipt = await MediaCipher.receipt(owner, grant);
              if (!api.current) return;
              await api.call(action, {'id': id, 'receipt': receipt});
            }
            await vault.clearStaging(id);
          }
          await box.delete(key);
        } on NovaMemberException catch (failure) {
          if (failure.code == 'not-found' ||
              failure.code == 'permission-denied' ||
              failure.message == 'media_published') {
            if (action == 'visibility' &&
                (await vault.entry(id))?.sent == false) {
              await vault.discardPending(id);
            }
            await box.delete(key);
            continue;
          }
          if (failure.code == 'failed-precondition' ||
              failure.code == 'data-loss')
            continue;
          rethrow;
        }
      }
    }
  }
}

String _transferKey(String operation, String owner, String id) =>
    'nchat_$operation:${sha256.convert(utf8.encode(owner))}:$id';

class _Pool {
  int limit = 2;
  int _active = 0;
  final _waiters = <Completer<void>>[];
  Future<T> run<T>(Future<T> Function() body) async {
    if (_active >= limit) {
      final slot = Completer<void>();
      _waiters.add(slot);
      await slot.future;
    } else {
      _active++;
    }
    try {
      return await body();
    } finally {
      if (_waiters.isNotEmpty && _active <= limit) {
        _waiters.removeAt(0).complete();
      } else {
        _active--;
      }
    }
  }
}
