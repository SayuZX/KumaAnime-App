import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/stickers/services/sticker_registry.dart';

import '../settings/appearance/appearance_config.dart';
import '../settings/configuration/schema.dart';
import '../settings/controllers/settings.dart';
import 'archive.dart';
import 'drive.dart';
import 'policy.dart';
import 'restored_history.dart';

const _chatKeys = {
  'swipeReply',
  'doubleTap',
  'typing',
  'autoDraft',
  'showUnread',
  'keepArchived',
  'linkPreview',
  'autoGif',
  'animateStickers',
  'autoVoice',
  'sendOnEnter',
  'swipeRight',
  'swipeRightFull',
  'swipeLeft',
  'swipeLeftFull',
  'quickReaction',
  'nickname',
  'haptics',
  'autoWifi',
  'retentionDays',
  'autoMobile',
  'autoRoaming',
  'maxDownloadMB',
  'compressImages',
  'photoTransferQuality',
  'videoTransferQuality',
  'videoUploadQuality',
  'thumbnailQuality',
  'stripMetadata',
  'notifications',
  'sound',
  'vibration',
  'quietHours',
  'quietStart',
  'quietEnd',
  'muteUntil',
  'notifyMentions',
  'notifyReplies',
  'notifyReactions',
  'disableAnimations',
  'largeText',
  'boldText',
  'highContrast',
  'reduceTransparency',
  'disableBlur',
  'simplifiedChat',
  'appearanceLibrary',
  'archived',
  'favorites',
  'pinned',
  'unreadMarks',
  'folders',
  'savedMessages',
  'fontSize',
  'bubbleRadius',
  'incomingColor',
  'outgoingColor',
  'density',
  'appearance',
};
const _wallKeys = {'wallpaper', ...AppearanceConfig.localKeys};

/// Only project model fields. Do not serialize the entire Hive box, database
/// documents, invite links, SDK credentials, pending writes or media grants.
Data chatProjection(ChatMessage row) {
  if (row.extras['viewOnce'] == true) throw invalidBackup;
  final data = row.toMap()
    ..['id'] = row.id
    ..['createdAt'] = row.createdAt?.toUtc().toIso8601String()
    ..remove('hiddenFor');
  if (row.replyToId.isNotEmpty) {
    data
      ..remove('replyPreview')
      ..remove('replySenderId')
      ..remove('replySenderName');
  }
  for (final field in const ['mediaUrl', 'senderAvatar', 'thumbnailUrl', 'thumbnail']) {
    final value = data[field];
    if (value is String) {
      if (row.type == MessageType.sticker &&
          (field == 'mediaUrl' && StickerRegistry.registered(value) ||
              (field == 'mediaUrl' || field == 'thumbnail') && _telegram.hasMatch(value))) continue;
      final uri = Uri.tryParse(value);
      if (uri == null ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.scheme != 'https') {
        data.remove(field);
      }
    }
  }
  return _safe(data) as Data;
}

final _telegram = RegExp(r'^tg:[\w-]{1,512}$');
final _sensitive = RegExp(
  r'(?:token|secret|password|authorization|privatekey|credential|session|proof|envelope|accesskey|recoverykey|signedurl)',
  caseSensitive: false,
);
Object? _safe(Object? value) => switch (value) {
  Timestamp t => t.toDate().toUtc().toIso8601String(),
  DateTime t => t.toUtc().toIso8601String(),
  Map map => <String, dynamic>{
    for (final entry in map.entries)
      if (entry.key is String && !_sensitive.hasMatch(entry.key))
        entry.key as String: _safe(entry.value),
  },
  List list => list.map(_safe).toList(),
  _ => value,
};

bool visibleMessage(ChatMessage row, String owner, DateTime? cutoff) =>
    row.extras['viewOnce'] != true &&
    !row.deleted &&
    !row.isHiddenFor(owner) &&
    row.createdAt != null &&
    (cutoff == null || row.createdAt!.isAfter(cutoff));

/// Restore only a missing current-window row. A concurrent local edit, local
/// deletion tombstone, or newer first page always wins by message ID.
Future<void> mergeWindow(
  Box box,
  String owner,
  String room,
  Iterable<ChatMessage> rows,
) async {
  final key = 'chat_cache_$room:$owner';
  final current = box.get(key) as List? ?? const [];
  final byId = <String, Map>{
    for (final row in current.whereType<Map>())
      if (row['id'] is String) row['id'] as String: row,
  };
  var changed = false;
  for (final row in rows) {
    if (row.extras['viewOnce'] == true ||
        row.deleted ||
        row.isHiddenFor(owner) ||
        byId.containsKey(row.id))
      continue;
    byId[row.id] = chatProjection(row);
    changed = true;
  }
  if (!changed) return;
  int time(Map row) =>
      DateTime.tryParse('${row['createdAt']}')?.microsecondsSinceEpoch ?? 0;
  final next = byId.values.toList()
    ..sort((a, b) {
      final order = time(b).compareTo(time(a));
      return order == 0
          ? (b['id'] as String).compareTo(a['id'] as String)
          : order;
    });
  await box.put(key, next.take(ChatTimeline.pageSize).toList());
}

class BackupChats {
  BackupChats(this.owner, this.check);
  final String owner;
  final Future<void> Function() check;
  final _settings = NChatSettings.instance;
  final _chat = ChatService.instance;

  void guard() {
    if (_chat.uid != owner || _settings.owner != owner) throw accountChanged;
  }

  Future<Map<String, Conversation>> conversations() async {
    guard();
    final rooms = await _chat.fetchConversations();
    guard();
    return {for (final room in rooms) room.id: room};
  }

  /// Ascending pages keep complete historical pages byte-stable as new
  /// messages arrive. A deterministic ID tie-break handles equal timestamps.
  Stream<List<ChatMessage>> pages(Conversation room) async* {
    final cutoff = room.clearedAt[owner];
    var base = NovaStore.instance
        .collection('chats')
        .doc(room.id)
        .collection('messages')
        .orderBy('createdAt')
        .orderBy(NovaField.documentId);
    if (cutoff != null)
      base = base.where('createdAt', isGreaterThan: Timestamp.fromDate(cutoff));
    const pageSize = 100;
    var query = base.limit(pageSize);
    var empty = true;
    while (true) {
      await check();
      guard();
      final page = await query.get(serverOnly: true);
      guard();
      final rows = page.docs
          .map((row) => ChatMessage.fromMap(row.data(), row.id))
          .where(
            (row) =>
                visibleMessage(row, owner, cutoff) && row.expiresAt == null,
          )
          .toList();
      if (rows.isNotEmpty) {
        empty = false;
        yield rows;
      }
      if (page.size < pageSize) break;
      query = base.startAfterDocument(page.docs.last).limit(pageSize);
    }
    if (empty) yield const [];
  }

  Data preferences(String? room, BackupPolicy policy) {
    guard();
    return {
      for (final key in {
        ...(policy.preferences ? _chatKeys : const <String>{}),
        if (policy.wallpapers) ..._wallKeys,
      })
        if (_settings.overridden(key, room: room))
          key: _safe(_settings.value(key, room: room)),
    };
  }

  Future<void> applyPreferences(String? room, Data source) async {
    guard();
    final values = <String, dynamic>{
      for (final e in source.entries)
        if ((_chatKeys.contains(e.key) || _wallKeys.contains(e.key)) &&
            !_settings.overridden(e.key, room: room) &&
            PreferenceSchema.accepts(e.key, e.value, room != null))
          e.key: e.value,
    };
    if (values.isNotEmpty && !await _settings.migrate(values, room: room))
      throw const BackupFailure(BackupIssue.storage);
  }

  Future<ChatMessage?> verify(Conversation room, String messageId) async {
    guard();
    final hit = (await _chat.fetchMessageHits(room.id, {messageId}))[messageId];
    guard();
    if (hit == null || !visibleMessage(hit, owner, room.clearedAt[owner]))
      return null;
    return hit;
  }

  Future<bool> restorePage(Conversation room, Object? data, Box box) async {
    if (data is! List || data.length > 100) throw invalidBackup;
    final rows = <String, ChatMessage>{};
    for (final raw in data) {
      if (raw is! Data || raw['id'] is! String) throw invalidBackup;
      final message = ChatMessage.fromMap(raw, raw['id']);
      if (visibleMessage(message, owner, room.clearedAt[owner]))
        rows[message.id] = message;
    }
    if (rows.isEmpty) return data.isEmpty;
    // The server is authoritative for edits, membership, clears and individual
    // deletions. A backup never re-publishes a message to the server.
    guard();
    final current = await _chat.fetchMessageHits(room.id, rows.keys.toSet());
    guard();
    final accepted = <ChatMessage>[];
    for (final entry in rows.entries) {
      final now = current[entry.key];
      final saved = entry.value;
      if (now == null ||
          !visibleMessage(now, owner, room.clearedAt[owner]) ||
          !now.createdAt!.isAtSameMomentAs(saved.createdAt!) ||
          now.senderId != saved.senderId)
        continue;
      final projection = chatProjection(now);
      accepted.add(
        jsonEncode(projection) == jsonEncode(chatProjection(saved))
            ? saved
            : ChatMessage.fromMap(projection, now.id),
      );
    }
    if (accepted.isNotEmpty) {
      await check();
      guard();
      await RestoredHistory.insert(owner, room.id, accepted);
      await check();
      guard();
      await mergeWindow(box, owner, room.id, accepted);
    }
    return accepted.length == data.length;
  }
}
