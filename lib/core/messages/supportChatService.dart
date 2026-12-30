import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/stickers/services/sticker_registry.dart';

class SupportChatException implements Exception {
  final String code;
  final String message;

  const SupportChatException(this.code, this.message);

  bool get isNotDeployed =>
      message == 'unknown_action' || code == 'unimplemented';

  String get diagnostic => message == code ? code : '$code: $message';

  @override
  String toString() => 'SupportChatException($code, $message)';
}

class SupportSchedule {
  final String timeZone;
  final int startHour;
  final int endHour;
  final bool isOpen;

  const SupportSchedule({
    required this.timeZone,
    required this.startHour,
    required this.endHour,
    required this.isOpen,
  });

  factory SupportSchedule.fromMap(Map<dynamic, dynamic> data) {
    final start = data['startHour'];
    final end = data['endHour'];
    if (data['timeZone'] != 'Asia/Jakarta' ||
        start is! int ||
        end is! int ||
        start < 0 ||
        start >= end ||
        end > 24 ||
        data['isOpen'] is! bool) {
      throw const SupportChatException('internal', 'invalid_support_schedule');
    }
    return SupportSchedule(
      timeZone: data['timeZone'] as String,
      startHour: start,
      endHour: end,
      isOpen: data['isOpen'] as bool,
    );
  }
}

class SupportUpload {
  final String uploadId;
  final String mediaUrl;
  final MessageType type;
  final String fileName;
  final int fileSize;
  final String mimeType;

  const SupportUpload({
    required this.uploadId,
    required this.mediaUrl,
    required this.type,
    required this.fileName,
    required this.fileSize,
    required this.mimeType,
  });

  factory SupportUpload.fromMap(Map<String, dynamic> data) {
    final id = (data['uploadId'] ?? '').toString().trim();
    final url = (data['mediaUrl'] ?? '').toString().trim();
    final type = MessageType.fromName(data['type']?.toString());
    final name = (data['fileName'] ?? '').toString().trim();
    final size = data['fileSize'];
    final mime = (data['mimeType'] ?? '').toString().trim();
    if (id.isEmpty ||
        Uri.tryParse(url)?.scheme != 'https' ||
        !SupportChatService.mediaTypes.contains(type) ||
        name.isEmpty ||
        size is! int ||
        size <= 0 ||
        mime.isEmpty) {
      throw const SupportChatException('internal', 'invalid_upload');
    }
    return SupportUpload(
      uploadId: id,
      mediaUrl: url,
      type: type,
      fileName: name,
      fileSize: size,
      mimeType: mime,
    );
  }
}

class SupportChatState {
  final Conversation conversation;
  final List<ChatMessage> messages;
  final SupportSchedule? supportSchedule;
  final bool waitingForStaff;

  const SupportChatState({
    required this.conversation,
    required this.messages,
    this.supportSchedule,
    this.waitingForStaff = false,
  });
}

class SupportChatService {
  SupportChatService._();

  static final SupportChatService instance = SupportChatService._();
  static const int pageSize = 50;
  static const int textLimit = 4096;
  static const mediaTypes = {
    MessageType.image,
    MessageType.video,
    MessageType.audio,
    MessageType.file,
  };

  final NovaStore _db = NovaStore.instance;
  late final FirebaseStorage _storage = FirebaseStorage.instance;
  Future<User>? _preparing;
  String? activeConversationId;

  String? get uid =>
      Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;

  Future<User> _prepare() async {
    if (!await FirebaseBootstrap.ensureInitialized()) {
      throw const SupportChatException('unavailable', 'firebase_unavailable');
    }
    if (FirebaseAuth.instance.currentUser == null) {
      await FirebaseBootstrap.ensureSignedIn();
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const SupportChatException(
        'unauthenticated',
        'anonymous_session_unavailable',
      );
    }
    return user;
  }

  Future<User> _readyUser() =>
      _preparing ??= _prepare().whenComplete(() => _preparing = null);

  Future<T> _run<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on SupportChatException {
      rethrow;
    } on FirebaseException catch (error) {
      throw SupportChatException(error.code, error.message ?? error.code);
    } on FormatException catch (error) {
      throw SupportChatException('invalid-argument', error.message);
    } catch (error) {
      throw SupportChatException('unavailable', error.toString());
    }
  }

  bool _isStaffRole(String role) => role == 'founder' || role == 'moderator';

  Future<Map<String, dynamic>> _profile(String uid) async =>
      (await _db.collection('users').doc(uid).get()).data() ??
      const <String, dynamic>{};

  String _roleOf(Map<String, dynamic> profile) =>
      (profile['role'] ?? 'member').toString().trim().toLowerCase();

  SupportSchedule _schedule() {
    final wib = DateTime.now().toUtc().add(const Duration(hours: 7));
    return SupportSchedule(
      timeZone: 'Asia/Jakarta',
      startHour: 9,
      endHour: 21,
      isOpen: wib.hour >= 9 && wib.hour < 21,
    );
  }

  Conversation _conversationFrom(
    NovaSnapshot snapshot, {
    bool requesterTitle = false,
  }) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null || data['kind'] != 'support') {
      throw const SupportChatException('not-found', 'conversation_not_found');
    }
    final mapped = Map<String, dynamic>.from(data);
    if (requesterTitle) {
      final name = (mapped['requesterName'] ?? '').toString().trim();
      if (name.isNotEmpty) mapped['name'] = name;
    }
    return Conversation.fromMap(mapped, snapshot.id);
  }

  ChatMessage _messageFrom(NovaRow snapshot) =>
      ChatMessage.fromMap(snapshot.data(), snapshot.id);

  bool _canAccess(Map<String, dynamic> conversation, User user, bool staff) =>
      staff || conversation['requesterId'] == user.uid;

  Future<Conversation> openConversation() => _run(() async {
    final user = await _readyUser();
    final profile = await _profile(user.uid);
    final role = _roleOf(profile);
    final ref = _db.collection('chats').doc('support_${user.uid}');
    final now = Timestamp.now();
    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(ref);
      if (existing.exists) return;
      final rawName =
          profile['displayName'] ??
          profile['nickname'] ??
          profile['username'] ??
          user.displayName ??
          (user.isAnonymous ? 'Guest' : 'Nova');
      final displayName = rawName.toString().trim();
      transaction.set(ref, {
        'participants': [user.uid],
        'requesterId': user.uid,
        'requesterName': displayName.isEmpty ? 'Nova' : displayName,
        'ownerId': '',
        'kind': 'support',
        'name': 'Nova Support',
        'description': 'Chat pribadi dengan tim dukungan Nova.',
        'avatar': '',
        'visibility': 'private',
        'admins': <String>[],
        'moderators': <String>[],
        'roleNames': {user.uid: role},
        'subscriberCount': 1,
        'verified': true,
        'hiddenFor': <String>[],
        'pinnedMessageIds': <String>[],
        'unread': {user.uid: 0},
        'lastRead': <String, Timestamp>{},
        'lastMessage': '',
        'lastMessageType': 'text',
        'lastSenderId': '',
        'lastMessageAt': now,
        'waitingForStaff': false,
        'createdAt': now,
        'updatedAt': now,
      });
    });
    return _conversationFrom(await ref.get());
  });

  Future<SupportChatState> state(String conversationId, {DateTime? before}) =>
      _run(() async {
        await _readyUser();
        final chatRef = _db.collection('chats').doc(conversationId);
        final chat = await chatRef.get();
        final conversation = _conversationFrom(chat);
        NovaQuery query = chatRef
            .collection('messages')
            .orderBy('createdAt', descending: true)
            .limit(pageSize);
        if (before != null) {
          query = query.where(
            'createdAt',
            isLessThan: Timestamp.fromDate(before),
          );
        }
        final snapshot = await query.get();
        final messages = snapshot.docs.map(_messageFrom).toList()
          ..sort(compareMessages);
        return SupportChatState(
          conversation: conversation,
          messages: messages,
          supportSchedule: _schedule(),
          waitingForStaff: chat.data()?['waitingForStaff'] == true,
        );
      });

  Future<List<Conversation>> inbox() => _run(() async {
    final user = await _readyUser();
    final staff = _isStaffRole(_roleOf(await _profile(user.uid)));
    if (!staff) {
      final own = await _db
          .collection('chats')
          .doc('support_${user.uid}')
          .get();
      return own.exists ? [_conversationFrom(own)] : <Conversation>[];
    }
    final snapshot = await _db
        .collection('chats')
        .where('kind', isEqualTo: 'support')
        .get();
    final items =
        snapshot.docs
            .map((doc) => _conversationFrom(doc, requesterTitle: true))
            .toList()
          ..sort((a, b) {
            final left =
                a.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final right =
                b.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return right.compareTo(left);
          });
    return items;
  });

  Future<String> sendText(
    String conversationId, {
    required String clientMessageId,
    required String text,
    MessageType type = MessageType.text,
    String? stickerId,
    String? uploadId,
    String? replyToId,
    int durationMs = 0,
    List<int> waveform = const [],
  }) => _run(() async {
    final trimmed = text.trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(clientMessageId)) {
      throw const SupportChatException(
        'invalid-argument',
        'invalid_client_message_id',
      );
    }
    if (trimmed.length > textLimit ||
        (type == MessageType.text && trimmed.isEmpty)) {
      throw const SupportChatException('invalid-argument', 'invalid_text');
    }
    final voice = durationMs != 0 || waveform.isNotEmpty;
    final seconds = (durationMs / 1000).round();
    if (voice &&
        (type != MessageType.audio ||
            seconds < 1 ||
            seconds > 3600 ||
            waveform.length > 1024 ||
            waveform.any((sample) => sample < 0 || sample > 255))) {
      throw const SupportChatException('invalid-argument', 'invalid_voice');
    }
    final uploadRequired = mediaTypes.contains(type);
    if (type == MessageType.sticker
        ? stickerId == null || !StickerRegistry.registered(stickerId) || trimmed.isNotEmpty
        : stickerId != null || (type != MessageType.text && !uploadRequired)) {
      throw const SupportChatException('invalid-argument', 'invalid_type');
    }
    if (uploadRequired ? (uploadId?.trim().isEmpty ?? true) : uploadId != null) {
      throw const SupportChatException('invalid-argument', 'invalid_upload');
    }

    final user = await _readyUser();
    final profile = await _profile(user.uid);
    final role = _roleOf(profile);
    final staff = _isStaffRole(role);
    final chatRef = _db.collection('chats').doc(conversationId);
    final messageRef = chatRef.collection('messages').doc(clientMessageId);
    final uploadRef = uploadRequired
        ? chatRef.collection('uploads').doc(uploadId)
        : null;
    final now = Timestamp.now();
    return _db.runTransaction((transaction) async {
      final chat = await transaction.get(chatRef);
      final chatData = chat.data();
      if (!chat.exists || chatData == null || chatData['kind'] != 'support') {
        throw const SupportChatException('not-found', 'conversation_not_found');
      }
      if (!_canAccess(chatData, user, staff)) {
        throw const SupportChatException(
          'permission-denied',
          'support_access_denied',
        );
      }
      final existing = await transaction.get(messageRef);
      if (existing.exists) return existing.id;

      Map<String, dynamic>? upload;
      if (uploadRef != null) {
        final uploadSnapshot = await transaction.get(uploadRef);
        upload = uploadSnapshot.data();
        if (!uploadSnapshot.exists ||
            upload == null ||
            upload['ownerUid'] != user.uid ||
            upload['kind'] != type.name ||
            upload['used'] == true) {
          throw const SupportChatException(
            'failed-precondition',
            'upload_unavailable',
          );
        }
      }

      final senderName =
          (profile['displayName'] ??
                  profile['nickname'] ??
                  profile['username'] ??
                  user.displayName ??
                  (user.isAnonymous ? 'Guest' : 'Nova'))
              .toString()
              .trim();
      final senderAvatar =
          (profile['photoURL'] ??
                  profile['avatarUrl'] ??
                  profile['avatar'] ??
                  user.photoURL ??
                  '')
              .toString()
              .trim();
      transaction.set(messageRef, {
        'senderId': user.uid,
        'senderName': senderName,
        'senderRole': role,
        'senderAvatar': senderAvatar,
        'clientMessageId': clientMessageId,
        'type': type.name,
        'text': trimmed,
        'mediaUrl': stickerId ?? upload?['mediaUrl'] ?? '',
        if (voice) ...{
          'subtype': 'voice',
          'duration': seconds,
          'waveform': waveform,
        },
        'fileName': upload?['fileName'] ?? '',
        'fileSize': upload?['fileSize'] ?? 0,
        'replyToId': replyToId ?? '',
        'replyPreview': '',
        'replySenderId': '',
        'replySenderName': '',
        'reactions': <String, List<String>>{},
        'edited': false,
        'deleted': false,
        'hiddenFor': <String>[],
        'suppressNotification': false,
        'createdAt': now,
      });

      final unread = <String, int>{};
      final rawUnread = chatData['unread'];
      if (rawUnread is Map) {
        rawUnread.forEach((key, value) {
          if (value is num) unread[key.toString()] = value.toInt();
        });
      }
      final requesterId = (chatData['requesterId'] ?? '').toString();
      if (staff && requesterId.isNotEmpty && requesterId != user.uid) {
        unread[requesterId] = (unread[requesterId] ?? 0) + 1;
      } else {
        unread[user.uid] = 0;
      }
      transaction.update(chatRef, {
        'lastMessage': trimmed.isNotEmpty ? trimmed : type.name,
        'lastMessageType': type.name,
        'lastSenderId': user.uid,
        'lastMessageAt': now,
        'updatedAt': now,
        'waitingForStaff': !staff,
        'unread': unread,
      });
      if (uploadRef != null) {
        transaction.update(uploadRef, {
          'used': true,
          'usedByMessageId': clientMessageId,
          'usedAt': now,
        });
      }
      return clientMessageId;
    });
  });

  Future<SupportUpload> upload(
    String conversationId, {
    required String clientUploadId,
    required MessageType type,
    required String name,
    required String mimeType,
    required String data,
  }) => _run(() async {
    if (!mediaTypes.contains(type) ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(clientUploadId)) {
      throw const SupportChatException('invalid-argument', 'invalid_upload');
    }
    final user = await _readyUser();
    final chatRef = _db.collection('chats').doc(conversationId);
    final uploadId = 'u_${user.uid}_$clientUploadId';
    final uploadRef = chatRef.collection('uploads').doc(uploadId);
    final existing = await uploadRef.get();
    if (existing.exists) {
      return SupportUpload.fromMap({
        ...existing.data()!,
        'uploadId': existing.id,
        'type': existing.data()!['kind'],
      });
    }

    final bytes = Uint8List.fromList(base64Decode(data));
    final maxBytes = switch (type) {
      MessageType.image => 5 * 1024 * 1024,
      MessageType.video => 50 * 1024 * 1024,
      MessageType.audio => 10 * 1024 * 1024,
      MessageType.file => 20 * 1024 * 1024,
      _ => 0,
    };
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const SupportChatException('invalid-argument', 'upload_too_large');
    }
    final safeName = name.replaceAll(RegExp(r'[\\/\u0000-\u001f]'), '_').trim();
    if (safeName.isEmpty) {
      throw const SupportChatException(
        'invalid-argument',
        'invalid_upload_name',
      );
    }
    final folder = switch (type) {
      MessageType.image => 'img',
      MessageType.video => 'vid',
      MessageType.audio => 'aud',
      MessageType.file => 'doc',
      _ => 'doc',
    };
    final storageRef = _storage.ref(
      'chat_media/$conversationId/$folder/'
      '${user.uid}_${clientUploadId}_$safeName',
    );
    try {
      await storageRef.putData(bytes, SettableMetadata(contentType: mimeType));
      final mediaUrl = await storageRef.getDownloadURL();
      final record = {
        'ownerUid': user.uid,
        'conversationId': conversationId,
        'clientUploadId': clientUploadId,
        'kind': type.name,
        'mediaUrl': mediaUrl,
        'fileName': safeName,
        'fileSize': bytes.length,
        'mimeType': mimeType,
        'used': false,
        'createdAt': Timestamp.now(),
      };
      await uploadRef.set(record);
      return SupportUpload.fromMap({
        ...record,
        'uploadId': uploadId,
        'type': type.name,
      });
    } catch (_) {
      try {
        await storageRef.delete();
      } catch (_) {}
      rethrow;
    }
  });

  Future<void> markRead(String conversationId) => _run(() async {
    final user = await _readyUser();
    await _db.collection('chats').doc(conversationId).update({
      'unread.${user.uid}': 0,
      'lastRead.${user.uid}': Timestamp.now(),
    });
  });

  Future<void> registerDevice({
    required String deviceId,
    required String token,
    required String platform,
    required String locale,
    required bool notificationsAllowed,
  }) => _run(() async {
    final user = await _readyUser();
    await _db
        .collection('users')
        .doc(user.uid)
        .collection('devices')
        .doc(deviceId)
        .set({
          'fcmToken': token,
          'platform': platform,
          'locale': locale,
          'notificationsAllowed': notificationsAllowed,
          'updatedAt': Timestamp.now(),
        }, merge: true);
  });

  Future<void> unregisterDevice(String deviceId) => _run(() async {
    final user = await _readyUser();
    await _db
        .collection('users')
        .doc(user.uid)
        .collection('devices')
        .doc(deviceId)
        .delete();
  });

  Stream<SupportChatState> watchState(String conversationId) async* {
    final owner = (await _readyUser()).uid;
    if (owner != uid) return;
    final chatRef = _db.collection('chats').doc(conversationId);
    final query = chatRef
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(pageSize);
    yield* Stream<SupportChatState>.multi((listener) {
      NovaSnapshot? chat;
      List<ChatMessage>? messages;
      void publish() {
        final current = chat;
        final page = messages;
        if (current == null ||
            page == null ||
            owner != uid ||
            listener.isClosed)
          return;
        listener.add(
          SupportChatState(
            conversation: _conversationFrom(current),
            messages: page,
            supportSchedule: _schedule(),
            waitingForStaff: current.data()?['waitingForStaff'] == true,
          ),
        );
      }

      void fail(Object error, StackTrace trace) {
        if (listener.isClosed) return;
        listener.addError(error, trace);
        listener.close();
      }

      final room = chatRef
          .snapshots(serverOnly: true)
          .listen(
            (doc) {
              if (!doc.exists || doc.data()?['kind'] != 'support') {
                fail(
                  const SupportChatException(
                    'not-found',
                    'conversation_not_found',
                  ),
                  StackTrace.current,
                );
                return;
              }
              chat = doc;
              publish();
            },
            onError: fail,
            onDone: listener.close,
          );
      final timeline = query
          .snapshots(serverOnly: true)
          .listen(
            (snapshot) {
              messages = snapshot.docs.map(_messageFrom).toList()
                ..sort(compareMessages);
              publish();
            },
            onError: fail,
            onDone: listener.close,
          );
      listener.onCancel = () async {
        await Future.wait([room.cancel(), timeline.cancel()]);
      };
    });
  }

  Stream<List<Conversation>> watchInbox() async* {
    final user = await _readyUser();
    final staff = _isStaffRole(_roleOf(await _profile(user.uid)));
    if (!staff) {
      yield* _db
          .collection('chats')
          .doc('support_${user.uid}')
          .snapshots()
          .map(
            (snapshot) => snapshot.exists
                ? [_conversationFrom(snapshot)]
                : <Conversation>[],
          );
      return;
    }
    yield* _db
        .collection('chats')
        .where('kind', isEqualTo: 'support')
        .snapshots()
        .map((snapshot) {
          final items =
              snapshot.docs
                  .map((doc) => _conversationFrom(doc, requesterTitle: true))
                  .toList()
                ..sort((a, b) {
                  final left =
                      a.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
                  final right =
                      b.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
                  return right.compareTo(left);
                });
          return items;
        });
  }

  static int compareMessages(ChatMessage a, ChatMessage b) {
    final left = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final right = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final byDate = right.compareTo(left);
    return byDate != 0 ? byDate : b.id.compareTo(a.id);
  }
}
