import 'dart:async';

import 'package:flutter/foundation.dart' show Listenable;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/auth/models/user_role.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/core/requests/request_metadata.dart'
    show requestHttpsUri;
import 'package:kumaanime/core/social/socialService.dart';

abstract interface class RequestFeedSource {
  Listenable get sessionChanges;
  String? get uid;
  Future<bool> canModerate();
  Future<List<ContentRequest>> cachedRequests();
  Stream<RequestWindow> watchFeed(
    RequestFilter filter,
    int limit,
    String search,
  );
}

class AnimeRequestService implements RequestFeedSource {
  AnimeRequestService._();

  static final AnimeRequestService instance = AnimeRequestService._();

  static const pageSize = 20;
  static const _cacheKey = 'content_requests_cache';
  final _social = SocialService.instance;

  bool get available => uid != null;

  @override
  Listenable get sessionChanges => _social.profileNotifier;

  @override
  String? get uid =>
      FirebaseBootstrap.supportsMobile ? _social.memberUid : null;

  NovaCollection get _requests =>
      NovaStore.instance.collection('content_requests');

  @override
  Future<bool> canModerate() async {
    final owner = uid;
    if (owner == null) return false;
    final gate = RoleGate.instance;
    final role = await gate.fetchRole();
    bool staff(String value) =>
        UserRole.fromString(value).hasAtLeast(UserRole.moderator);
    return uid == owner && (staff(role) || gate.permissions.any(staff));
  }

  RequestError? validate(ContentRequest request) {
    if (!RequestLimits.validTitleLength(request.title.trim())) {
      return RequestError.title;
    }
    if (!RequestLimits.validReasonLength(request.reason.trim())) {
      return RequestError.reason;
    }
    if (!RequestLimits.validCount(request.count)) {
      return request.category.episodic
          ? RequestError.episodes
          : RequestError.duration;
    }
    if (!RequestLimits.validYear(request.year, category: request.category))
      return RequestError.year;
    if (request.type.category != request.category ||
        request.notes.length > RequestLimits.notes ||
        request.synopsis.length > RequestLimits.synopsis ||
        request.releaseStatus.length > 48 ||
        (request.poster.isNotEmpty &&
            requestHttpsUri(request.poster) == null) ||
        request.genre.length > RequestLimits.shortText ||
        request.creator.length > RequestLimits.shortText ||
        request.altTitle.length > RequestLimits.shortText) {
      return RequestError.sendFailed;
    }
    return null;
  }

  Future<Map<String, dynamic>> _call(
    String action,
    String id, {
    bool comment = false,
    Map<String, dynamic> data = const {},
  }) async {
    final owner = uid;
    if (owner == null) throw Exception('sign_in_required');
    return _social.callAsMember(
      owner,
      comment ? 'contentRequestComment' : 'contentRequestChange',
      {'action': action, if (id.isNotEmpty) 'id': id, ...data},
    );
  }

  Future<String?> duplicate(RequestCategory category, String title) async {
    final result = await _call(
      'lookup',
      '',
      data: {'category': category.name, 'title': title},
    );
    final id = result['id'] as String;
    return id.isEmpty ? null : id;
  }

  Future<String> save(ContentRequest request) async {
    final error = validate(request);
    if (error != null) throw FormatException(error.name);
    if (request.requesterId.isNotEmpty && request.requesterId != uid)
      throw Exception('account_changed');
    final result = await _call(
      request.id.isEmpty ? 'submit' : 'edit',
      request.id,
      data: {'fields': request.submissionFields()},
    );
    return result['id'] as String;
  }

  Future<void> cancel(String id) async {
    await _call('cancel', id);
  }

  Future<void> review(
    String id, {
    required RequestStatus status,
    required int progress,
    required String rejectionReason,
    required String contentUrl,
    required RequestPriority priority,
  }) async {
    await _call(
      'review',
      id,
      data: {
        'status': status.name,
        'progress': progress,
        'rejectionReason': rejectionReason.trim(),
        'contentUrl': contentUrl.trim(),
        'priority': priority.name,
      },
    );
  }

  Future<int> setVote(String id, bool voted) async {
    final response = await _call('vote', id, data: {'voted': voted});
    return response['votes'] as int;
  }

  Stream<bool> watchVote(String id) {
    final owner = uid;
    if (owner == null) return Stream.value(false);
    return _requests
        .doc(id)
        .collection('votes')
        .doc(owner)
        .snapshots()
        .map((doc) => doc.exists && uid == owner)
        .distinct();
  }

  Stream<ContentRequest?> watchRequest(String requestId) {
    if (!available) return Stream.value(null);
    return _requests
        .doc(requestId)
        .snapshots()
        .map(
          (snap) => snap.exists
              ? ContentRequest.fromMap(snap.data()!, snap.id)
              : null,
        );
  }

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : Hive.openBox(name);
  }

  @override
  Future<List<ContentRequest>> cachedRequests() async {
    try {
      final raw = (await _box()).get(_cacheKey);
      if (raw is! List) return const [];
      final saved = <ContentRequest>[];
      for (final row in raw.whereType<Map>()) {
        final id = row['id'];
        if (id is! String ||
            id.isEmpty ||
            row['status'] == RequestStatus.cancelled.name)
          continue;
        saved.add(ContentRequest.fromMap(row.cast<String, dynamic>(), id));
      }
      return saved;
    } on HiveError catch (error) {
      Logs.app.log('[REQUESTS] Cache read: ${error.runtimeType}');
      return const [];
    }
  }

  Future<void> _remember(String owner, List<ContentRequest> items) async {
    try {
      final box = await _box();
      if (uid != owner) return;
      await box.put(_cacheKey, [
        for (final r in items.take(pageSize))
          if (r.status != RequestStatus.cancelled) {...r.toMap(), 'id': r.id},
      ]);
    } on HiveError catch (error) {
      Logs.app.log('[REQUESTS] Cache write: ${error.runtimeType}');
    }
  }

  // A single live window keeps vote reordering, deletes and inserts consistent
  // across page boundaries. Only the unfiltered public first page goes to Hive.
  @override
  Stream<RequestWindow> watchFeed(
    RequestFilter filter,
    int limit,
    String search,
  ) {
    final owner = uid;
    if (owner == null) return Stream.error(Exception('sign_in_required'));
    final cache =
        search.isEmpty &&
        !filter.mine &&
        filter.category == null &&
        filter.status == null &&
        filter.order == RequestOrder.newest &&
        limit == pageSize;
    final query = search.isEmpty
        ? _requests.where('feedKeys', arrayContains: filter.feedKey(owner))
        : _requests.where(
            'searchKeys',
            arrayContains: RequestFilter.searchKey(search),
          );
    return query
        .orderBy(filter.order.field, descending: true)
        .limit(limit + 1)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs;
          final items = [
            for (final doc in docs.take(limit))
              ContentRequest.fromMap(doc.data(), doc.id),
          ];
          final offline = snapshot.fromCache;
          if (cache && !offline) unawaited(_remember(owner, items));
          return (items: items, hasMore: docs.length > limit, cached: offline);
        });
  }

  Stream<List<RequestComment>> watchComments(
    String requestId, {
    int limit = 50,
  }) {
    if (!available) return Stream.value(const []);
    return _requests
        .doc(requestId)
        .collection('comments')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) {
          final comments = [
            for (final doc in snap.docs.reversed)
              RequestComment.fromMap(doc.data(), doc.id),
          ];
          unawaited(
            _social.hydrateUserProfiles(comments.map((comment) => comment.uid)),
          );
          return comments;
        });
  }

  /// Groups a flat comment list into threads ordered by [sort].
  ///
  /// Replies always stay oldest-first inside their thread — a conversation
  /// reads top to bottom regardless of how the roots are ordered. Replies whose
  /// parent was hard-deleted are promoted to roots so they are never lost.
  List<RequestThread> buildThreads(
    List<RequestComment> comments, {
    RequestCommentSort sort = RequestCommentSort.newest,
  }) {
    if (comments.isEmpty) return const [];

    final byId = {for (final c in comments) c.id: c};
    final roots = <RequestComment>[];
    final repliesByRoot = <String, List<RequestComment>>{};

    for (final comment in comments) {
      if (!comment.isReply) {
        roots.add(comment);
        continue;
      }
      final root = _resolveRoot(comment, byId);
      if (root == null) {
        roots.add(comment);
      } else {
        repliesByRoot.putIfAbsent(root, () => []).add(comment);
      }
    }

    final threads = roots.map((root) {
      final replies = repliesByRoot[root.id] ?? const <RequestComment>[];
      final ordered = [...replies]
        ..sort((a, b) {
          final at = a.createdAt;
          final bt = b.createdAt;
          if (at == null || bt == null) return 0;
          return at.compareTo(bt);
        });
      return RequestThread(root: root, replies: ordered);
    }).toList();

    threads.sort((a, b) {
      if (a.root.pinned != b.root.pinned) return a.root.pinned ? -1 : 1;
      switch (sort) {
        case RequestCommentSort.top:
          final diff = b.engagement.compareTo(a.engagement);
          if (diff != 0) return diff;
          return _compareCreated(b.root, a.root);
        case RequestCommentSort.oldest:
          return _compareCreated(a.root, b.root);
        case RequestCommentSort.newest:
          return _compareCreated(b.root, a.root);
      }
    });
    return threads;
  }

  int _compareCreated(RequestComment a, RequestComment b) {
    final at = a.createdAt;
    final bt = b.createdAt;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return at.compareTo(bt);
  }

  /// Walks up to the owning root, tolerating documents written before `rootId`
  /// existed. Returns null when the chain is broken so the caller can promote.
  String? _resolveRoot(
    RequestComment comment,
    Map<String, RequestComment> byId,
  ) {
    if (comment.rootId.isNotEmpty && byId.containsKey(comment.rootId)) {
      return comment.rootId;
    }
    var current = comment;
    for (var hop = 0; hop < 8; hop++) {
      final parent = byId[current.replyToId];
      if (parent == null) return null;
      if (!parent.isReply) return parent.id;
      current = parent;
    }
    return null;
  }

  Future<void> addComment(
    String requestId,
    String text, {
    RequestComment? parent,
  }) async {
    await _call(
      'add',
      requestId,
      comment: true,
      data: {'text': text.trim(), if (parent != null) 'replyToId': parent.id},
    );
  }

  Future<void> editComment(
    String requestId,
    String commentId,
    String text,
  ) async {
    await _call(
      'edit',
      requestId,
      comment: true,
      data: {'commentId': commentId, 'text': text.trim()},
    );
  }

  Future<void> setCommentPinned(
    String requestId,
    String commentId,
    bool pinned,
  ) async {
    await _call(
      'pin',
      requestId,
      comment: true,
      data: {'commentId': commentId, 'pinned': pinned},
    );
  }

  Future<void> deleteComment(String requestId, String commentId) async {
    await _call(
      'delete',
      requestId,
      comment: true,
      data: {'commentId': commentId},
    );
  }

  Future<bool> hasLikedComment(String requestId, String commentId) async {
    final owner = uid;
    if (owner == null) return false;
    final snap = await _requests
        .doc(requestId)
        .collection('comments')
        .doc(commentId)
        .collection('likes')
        .doc(owner)
        .get();
    return uid == owner && snap.exists;
  }

  Future<void> recordCommentShare(String requestId, String commentId) async {
    await _call(
      'share',
      requestId,
      comment: true,
      data: {'commentId': commentId},
    );
  }

  Future<bool> setCommentLike(
    String requestId,
    String commentId,
    bool liked,
  ) async {
    final result = await _call(
      'like',
      requestId,
      comment: true,
      data: {'commentId': commentId, 'liked': liked},
    );
    return result['liked'] as bool;
  }
}

typedef RequestWindow = ({
  List<ContentRequest> items,
  bool hasMore,
  bool cached,
});
