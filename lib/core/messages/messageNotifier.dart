import 'dart:async';

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/models/notification.dart';

/// The inbox updates delivery receipts and badges, but never presents a second
/// alert for the FCM event. The shared feed includes local cache replays.
class MessageNotifier {
  MessageNotifier._();
  static final instance = MessageNotifier._();

  StreamSubscription<List<Conversation>>? _sub;
  final Map<String, DateTime?> _unread = {};
  Timer? _heartbeat;
  String? _owner;
  int _count = 0;
  int? _lastBadge;
  int _generation = 0;

  void start() {
    final chat = ChatService.instance;
    final uid = chat.uid;
    if (uid != null && _owner == uid && _sub != null) return;
    stop();
    if (uid == null) return;
    _owner = uid;
    final generation = _generation;
    if (!NChatAccountService.instance.isLoadedFor(uid)) {
      unawaited(NChatAccountService.instance.load());
    }
    NChatSettings.instance.changes('badge').addListener(_syncBadge);
    _sub = chat.watchConversations().listen(
      (rows) {
        if (generation == _generation && uid == chat.uid)
          _onConversations(rows, uid);
      },
      onError: (Object error) =>
          Logs.messages.log('Inbox listener failed: ${error.runtimeType}'),
      onDone: () {
        if (generation == _generation) _sub = null;
      },
    );
    unawaited(chat.updatePresence(true));
    // Presence expires after 100 seconds. Leave 40 seconds for a slow radio.
    _heartbeat = Timer.periodic(const Duration(minutes: 1), (timer) {
      if (uid != chat.uid) {
        timer.cancel();
        return;
      }
      unawaited(chat.updatePresence(true));
    });
  }

  void stop() {
    _generation++;
    if (_owner == null) return;
    NChatSettings.instance.changes('badge').removeListener(_syncBadge);
    unawaited(_sub?.cancel());
    _sub = null;
    _heartbeat?.cancel();
    if (ChatService.instance.uid == _owner) {
      unawaited(ChatService.instance.updatePresence(false));
    }
    _owner = null;
    _unread.clear();
    _count = 0;
    _lastBadge = null;
  }

  void _syncBadge() {
    if (_owner == null || _owner != ChatService.instance.uid) return;
    final count = NChatSettings.instance.flag('badge') ? _count : 0;
    if (count == _lastBadge) return;
    _lastBadge = count;
    unawaited(
      AwesomeNotifications().setGlobalBadgeCounter(count).catchError((
        Object error,
      ) {
        _lastBadge = null;
        Logs.messages.log('Badge unavailable: ${error.runtimeType}');
      }),
    );
  }

  Future<void> _clear(String room, String uid, DateTime? through) async {
    if (through == null || uid != ChatService.instance.uid) return;
    try {
      await NotificationService().clearReadMessages(
        room,
        uid,
        through.millisecondsSinceEpoch,
      );
    } on Exception catch (error) {
      Logs.messages.log(
        'Message notification cleanup failed: ${error.runtimeType}',
      );
    }
  }

  void _onConversations(List<Conversation> conversations, String uid) {
    final chat = ChatService.instance;
    _count = 0;
    final missing = _unread.keys.toSet();
    for (final conv in conversations) {
      missing.remove(conv.id);
      final unread = conv.unread[uid] ?? 0;
      if (unread <= 0 || conv.isHiddenFor(uid)) {
        if (_unread.containsKey(conv.id)) {
          final previous = _unread.remove(conv.id);
          unawaited(_clear(conv.id, uid, conv.lastMessageAt ?? previous));
        }
        continue;
      }
      _count += unread;
      final last = conv.lastMessageAt;
      if (_unread[conv.id] == last) continue;
      _unread[conv.id] = last;
      if (conv.kind != 'support' &&
          conv.lastSenderId.isNotEmpty &&
          conv.lastSenderId != uid) {
        unawaited(chat.markDelivered(conv));
      }
    }
    // A block or lost membership removes the row altogether.
    for (final room in missing) {
      unawaited(_clear(room, uid, _unread.remove(room)));
    }
    _syncBadge();
  }
}
