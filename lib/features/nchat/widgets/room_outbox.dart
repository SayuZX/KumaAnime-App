import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/media/coordinator.dart';

/// The operation ID is minted once, before any IO, and survives every retry.
class PendingText {
  PendingText({
    required String sender,
    required String text,
    required this.reply,
    required this.replyName,
    MessageType type = MessageType.text,
    String url = '',
    this.localPath = '',
    this.original = false,
    this.durationMs = 0,
    this.bot = false,
    Map<String, dynamic> extras = const {},
  }) : paused = false,
       message = ChatMessage(
         id: newId(),
         senderId: sender,
         text: text,
         type: type,
         mediaUrl: url,
         createdAt: DateTime.now().toUtc(),
         replyToId: reply?.id ?? '',
         replyPreview: reply == null || reply.expiresAt != null
             ? ''
             : String.fromCharCodes(reply.preview.runes.take(2000)),
         extras: extras,
       );

  static String newId() =>
      'msg-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';

  PendingText.fromMap(Map data)
    : message = ChatMessage.fromMap(
        Map<String, dynamic>.from(data['body'] as Map),
        data['id'] as String,
      ),
      reply = data['reply'] == null
          ? null
          : ChatMessage.fromMap(
              Map<String, dynamic>.from(data['reply'] as Map),
              data['replyId'] as String,
            ),
      replyName = data['name'] as String,
      localPath = data['path'] as String,
      original = data['original'] == true,
      durationMs = data['duration'] as int,
      bot = data['bot'] == true,
      uploaded = data['uploaded'] as String,
      paused = data['paused'] == true,
      failed = data['failed'] == true,
      error = data['error'] as String?;

  Map<String, dynamic> toMap(String room) => {
    'room': room,
    'body': message.toMap(),
    'id': message.id,
    if (reply != null) ...{
      'reply': {
        'senderId': reply!.senderId,
        'text': reply!.expiresAt == null ? reply!.text : '',
        'type': reply!.type.name,
        if (reply!.expiresAt != null)
          'expiresAt': reply!.expiresAt!.toUtc().toIso8601String(),
      },
      'replyId': reply!.id,
    },
    'name': replyName,
    'path': localPath,
    'original': original,
    'duration': durationMs,
    'bot': bot,
    'uploaded': uploaded,
    'paused': paused,
    'failed': failed,
    'error': error,
  };

  final ChatMessage message;
  final ChatMessage? reply;
  final String replyName;
  final int durationMs;
  final bool original;
  final bool bot;
  String localPath;
  String uploaded = '';
  bool failed = false;
  bool saving = true;
  bool waiting = false;
  bool paused;
  final phase = ValueNotifier(TransferPhase.queued);
  bool submitting = false;
  String? error;
  String? serverId;
  Completer<void>? cancellation;
  final progress = ValueNotifier<double?>(null);
}

/// Server snapshots and send responses may arrive in either order. A peer's
/// copy of the same client ID must never acknowledge the current user's send.
class RoomOutbox extends ChangeNotifier {
  final _items = <PendingText>[];
  List<PendingText>? _cached;
  int get length => _items.length;
  bool get observed => hasListeners;
  List<PendingText> get snapshot => _cached ??= List.unmodifiable(_items);
  bool contains(PendingText pending) => _items.contains(pending);

  void stage(PendingText pending) {
    if (_items.any((item) => item.message.id == pending.message.id)) return;
    final firstOlder = _items.indexWhere(
      (old) => !old.message.createdAt!.isAfter(pending.message.createdAt!),
    );
    _items.insert(firstOlder < 0 ? _items.length : firstOlder, pending);
    _cached = null;
    notifyListeners();
  }

  void changed(PendingText item) {
    if (contains(item)) notifyListeners();
  }

  void discard(PendingText pending) {
    if (!_items.remove(pending)) return;
    _cached = null;
    notifyListeners();
  }

  List<PendingText> acknowledge(List<ChatMessage> messages) {
    if (_items.isEmpty) return const [];
    final ids = <String, PendingText>{
      for (final item in _items) item.message.id: item,
      for (final item in _items)
        if (item.serverId != null) item.serverId!: item,
    };
    final matched = <PendingText>{};
    for (final message in messages) {
      final item = ids[message.id] ?? ids[message.extras['clientMessageId']];
      if (item != null && item.message.senderId == message.senderId)
        matched.add(item);
      if (matched.length == _items.length) break;
    }
    if (matched.isEmpty) return const [];
    _items.removeWhere(matched.contains);
    _cached = null;
    notifyListeners();
    return matched.toList(growable: false);
  }
}
