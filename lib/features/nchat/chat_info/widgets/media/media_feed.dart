import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

/// Use the room's disjoint live windows so a new message cannot shift an old
/// page, and expiry, edits and deletions apply to every loaded attachment.
final class MediaFeed extends ChangeNotifier {
  MediaFeed(this.room, this.tab, {this.sort = MediaSort.newest, this.through})
    : uid = ChatService.instance.uid {
    if (!current ||
        !room.participants.contains(uid) ||
        room.isHiddenFor(uid!)) {
      return;
    }
    final timeline = _timeline = ChatTimeline(
      owner: uid!,
      ascending: ascending,
      clearedAt: cutoff,
      watch: _watch,
    );
    timeline.addListener(_changed);
    timeline.start(cached: _cache());
  }

  final Conversation room;
  final SpaceMediaTab tab;
  final MediaSort sort;
  final DateTime? through;
  final String? uid;
  final profiles = <String, Map<String, String>>{};
  final _requested = <String>{};
  final _removed = <String>{};
  final _parsed = <String, List<SpaceAttachment>>{};
  final _messages = <String, ChatMessage>{};
  ChatTimeline? _timeline;
  bool _disposed = false;
  String _query = '';
  List<SpaceAttachment>? _visible;

  bool get current =>
      !_disposed && uid != null && uid == ChatService.instance.uid;
  bool get ascending => sort == MediaSort.oldest;
  DateTime? get cutoff => room.clearedAt[uid];
  bool get more => _timeline?.hasMore == true && !failed && !offline;
  bool get loading => _timeline?.loading == true && !offline && !failed;
  bool get failed => _timeline?.failure != null || _timeline == null;
  bool get offline => _timeline?.fromCache == true && _timeline?.loaded == true;
  bool get denied {
    if (_timeline == null) return true;
    final error = _timeline?.failure;
    return error is ChatAccessDenied ||
        error is FirebaseException &&
            const {
              'permission-denied',
              'unauthenticated',
              'not-found',
            }.contains(error.code);
  }

  DateTime? get _upper {
    final day = through;
    return day == null ? null : DateTime(day.year, day.month, day.day + 1);
  }

  Future<List<ChatMessage>> _cache() async {
    final rows = await ChatService.instance.cachedMessages(room.id);
    final upper = _upper;
    if (rows.isEmpty || upper == null && !ascending) return rows;
    final selected = upper == null
        ? rows.toList(growable: false)
        : rows.where((m) => m.createdAt?.isBefore(upper) == true).toList(growable: false);
    if (ascending && selected.length > 1) selected.sort(compareMediaTime);
    return selected;
  }

  Stream<ChatPage> _watch(ChatCursor? after, ChatCursor? end) {
    NovaQuery query = NovaStore.instance
        .collection('chats')
        .doc(room.id)
        .collection('messages');
    final types = tab.messageTypes;
    if (types != null) query = query.where('type', whereIn: types);
    if (cutoff != null)
      query = query.where(
        'createdAt',
        isGreaterThan: Timestamp.fromDate(cutoff!),
      );
    final upper = _upper;
    if (upper != null)
      query = query.where('createdAt', isLessThan: Timestamp.fromDate(upper));
    query = query
        .orderBy('createdAt', descending: !ascending)
        .orderBy(NovaField.documentId, descending: !ascending);
    if (after != null)
      query = query.startAfter([Timestamp.fromDate(after.time), after.id]);
    query = end == null
        ? query.limit(ChatTimeline.pageSize)
        : query.endAt([Timestamp.fromDate(end.time), end.id]).limit(ChatTimeline.windowLimit);
    return query
        .snapshots()
        .where((_) => current)
        .map(
          (page) => ChatPage([
            for (final doc in page.docs)
              ChatMessage.fromMap(doc.data(), doc.id),
          ], fromCache: page.fromCache),
        );
  }

  void _changed() {
    final timeline = _timeline!;
    if (!current || denied) {
      _requested.clear();
      _messages.clear();
      _parsed.clear();
      profiles.clear();
    } else {
      final missing = <String>[];
      for (final m in timeline.messages) {
        if (identical(_messages[m.id], m)) continue;
        _messages[m.id] = m;
        final items = sharedAttachments(
          [m],
          tab,
          uid!,
          cutoff,
        ).toList(growable: false);
        _parsed[m.id] = items;
        if (items.isNotEmpty &&
            m.senderId.isNotEmpty &&
            _requested.add(m.senderId))
          missing.add(m.senderId);
      }
      _messages.removeWhere((id, _) => timeline.indexOf(id) == null);
      _parsed.removeWhere((id, _) => timeline.indexOf(id) == null);
      if (missing.isNotEmpty) unawaited(_profiles(missing));
    }
    _visible = null;
    notifyListeners();
  }

  Future<void> _profiles(List<String> ids) async {
    try {
      final cards = await ChatService.instance.peerCards(ids);
      if (!current || denied) return;
      profiles.addAll(cards);
      if (nchatKindFrom(room.kind) == NChatKind.direct) {
        final peer = room.otherParticipant(uid!);
        final alias = NChatSettings.instance.text('nickname', room: room.id);
        if (alias.isNotEmpty)
          profiles[peer] = {...?profiles[peer], 'nickname': alias};
      }
      if (_query.isNotEmpty) _visible = null;
      notifyListeners();
    } on Exception {
      _requested.removeAll(ids);
    }
  }

  void watchViewport(Iterable<String> ids) {
    if (current && !denied) _timeline?.watchViewport(ids.toList(growable: false));
  }

  void next() => _timeline?.loadMore();

  List<SpaceAttachment> matching(String query) {
    if (!current || denied) return const [];
    if (_visible != null && query == _query) return _visible!;
    _query = query;
    final result = <SpaceAttachment>[
      for (final message in _timeline!.messages)
        if (!_removed.contains(message.id))
          for (final item in _parsed[message.id] ?? const <SpaceAttachment>[])
            if (query.isEmpty ||
                matchesMediaSearch(
                  item,
                  query,
                  attachmentSender(item.message, profiles),
                ))
              item,
    ];
    if (sort == MediaSort.name || sort == MediaSort.size) {
      result.sort((a, b) {
        final order = sort == MediaSort.name
            ? mediaName(a.message)
                  .toLowerCase()
                  .compareTo(mediaName(b.message).toLowerCase())
            : nchatFileSizeOf(b.message).compareTo(nchatFileSizeOf(a.message));
        return order == 0 ? compareMediaTime(b.message, a.message) : order;
      });
    }
    return _visible = result;
  }

  void remove(String id) {
    _removed.add(id);
    _visible = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timeline?.dispose();
    super.dispose();
  }
}
