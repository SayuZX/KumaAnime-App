import 'package:kumaanime/core/database/nova_store.dart';

enum RequestCategory {
  anime('Anime'),
  film('Movie'),
  series('Series'),
  music('Music'),
  donghua('Donghua'),
  manga('Manga'),
  manhwa('Manhwa'),
  manhua('Manhua'),
  comic('Comic'),
  novel('Novel');

  final String label;
  const RequestCategory(this.label);

  bool get readable => switch (this) {
    manga || manhwa || manhua || comic || novel => true,
    _ => false,
  };
  bool get episodic =>
      this == anime || this == series || this == donghua || readable;
  String get catalogKind => this == film ? 'movie' : name;

  static RequestCategory fromName(String? name) {
    if (name == 'movie') return RequestCategory.film;
    return RequestCategory.values.firstWhere(
      (c) => c.name == name,
      orElse: () => RequestCategory.anime,
    );
  }
}

enum RequestContentType {
  tv('TV', RequestCategory.anime),
  animeMovie('Anime Movie', RequestCategory.anime),
  ova('OVA', RequestCategory.anime),
  ona('ONA', RequestCategory.anime),
  special('Special', RequestCategory.anime),
  movie('Movie', RequestCategory.film),
  series('Series', RequestCategory.series),
  music('Music', RequestCategory.music),
  donghua('Donghua', RequestCategory.donghua),
  manga('Manga', RequestCategory.manga),
  manhwa('Manhwa', RequestCategory.manhwa),
  manhua('Manhua', RequestCategory.manhua),
  comic('Comic', RequestCategory.comic),
  novel('Novel', RequestCategory.novel);

  final String label;
  final RequestCategory category;
  const RequestContentType(this.label, this.category);

  static List<RequestContentType> forCategory(RequestCategory category) =>
      RequestContentType.values.where((t) => t.category == category).toList();

  static RequestContentType defaultFor(RequestCategory category) =>
      switch (category) {
        RequestCategory.anime => tv,
        RequestCategory.film => movie,
        RequestCategory.series => series,
        RequestCategory.music => music,
        RequestCategory.donghua => donghua,
        RequestCategory.manga => manga,
        RequestCategory.manhwa => manhwa,
        RequestCategory.manhua => manhua,
        RequestCategory.comic => comic,
        RequestCategory.novel => novel,
      };

  static RequestContentType fromName(
    String? name, {
    RequestCategory? category,
  }) {
    final raw = (name ?? '').trim();
    if (raw.isEmpty) return defaultFor(category ?? RequestCategory.anime);
    if (raw == 'movie' && category != RequestCategory.film) {
      return RequestContentType.animeMovie;
    }
    return RequestContentType.values.firstWhere(
      (t) => t.name == raw,
      orElse: () => defaultFor(category ?? RequestCategory.anime),
    );
  }
}

enum RequestPriority {
  low('Low', 0),
  normal('Normal', 1),
  high('High', 2);

  final String label;
  final int weight;
  const RequestPriority(this.label, this.weight);

  static RequestPriority fromName(String? name) {
    return RequestPriority.values.firstWhere(
      (p) => p.name == name,
      orElse: () => RequestPriority.normal,
    );
  }
}

enum RequestStatus {
  pending('Pending', 0xFFE6AE23),
  underReview('Under Review', 0xFF448BEB),
  processing('Processing', 0xFF9B74EF),
  completed('Completed', 0xFF29AD76),
  rejected('Rejected', 0xFFE45560),
  cancelled('Cancelled', 0xFF92929D);

  final String label;
  final int colorValue;
  const RequestStatus(this.label, this.colorValue);

  static RequestStatus fromName(String? name) {
    if (name == 'approved' || name == 'inProgress') return processing;
    if (name == 'uploaded') return completed;
    return RequestStatus.values.firstWhere(
      (s) => s.name == name,
      orElse: () => RequestStatus.pending,
    );
  }
}

enum RequestOrder {
  newest('createdAt'),
  trending('trendingScore'),
  mostRequested('votes'),
  priority('priorityScore'),
  updated('updatedAt');

  const RequestOrder(this.field);
  final String field;
}

class RequestFilter {
  const RequestFilter({
    this.category,
    this.status,
    this.mine = false,
    this.order = RequestOrder.newest,
  });
  final RequestCategory? category;
  final RequestStatus? status;
  final bool mine;
  final RequestOrder order;

  RequestFilter withCategory(RequestCategory? value) =>
      RequestFilter(category: value, status: status, mine: mine, order: order);

  RequestFilter withStatus(RequestStatus? value) => RequestFilter(
    category: category,
    status: value,
    mine: mine,
    order: order,
  );

  RequestFilter withOrder(RequestOrder value) => RequestFilter(
    category: category,
    status: status,
    mine: mine,
    order: value,
  );

  RequestFilter toggleMine() => RequestFilter(
    category: category,
    mine: !mine,
    order: mine ? RequestOrder.newest : RequestOrder.updated,
  );

  RequestFilter forReview(bool enabled) => RequestFilter(
    category: category,
    order: enabled ? RequestOrder.priority : RequestOrder.newest,
  );

  String feedKey(String uid) =>
      '${category?.name ?? '*'}:${status?.name ?? '*'}:${mine ? 'u$uid' : '*'}';

  static String searchKey(String query) =>
      String.fromCharCodes(query.trim().toLowerCase().runes.take(3)).trim();

  bool accepts(
    ContentRequest item,
    String? owner,
    String query, {
    bool reviewing = false,
  }) =>
      (!reviewing || item.active || status != null) &&
      (!mine || item.requesterId == owner) &&
      (mine || item.status != RequestStatus.cancelled) &&
      (status == null || item.status == status) &&
      (category == null || item.category == category) &&
      item.matches(query);
}

DateTime? _requestTime(Object? raw) => switch (raw) {
  Timestamp value => value.toDate(),
  DateTime value => value,
  String value => DateTime.tryParse(value),
  int value when value > 0 && value <= 8640000000000000 =>
    DateTime.fromMillisecondsSinceEpoch(value),
  _ => null,
};

class RequestEvent {
  const RequestEvent({
    required this.status,
    required this.progress,
    this.at,
    this.reason = '',
  });
  final RequestStatus status;
  final int progress;
  final DateTime? at;
  final String reason;

  factory RequestEvent.fromMap(Map data) => RequestEvent(
    status: RequestStatus.fromName(data['status']?.toString()),
    progress: (int.tryParse('${data['progress']}') ?? 0).clamp(0, 100),
    at: _requestTime(data['at']),
    reason: data['reason']?.toString() ?? '',
  );

  Map<String, dynamic> toMap() => {
    'status': status.name,
    'progress': progress,
    'at': at?.toIso8601String(),
    'reason': reason,
  };
}

abstract final class RequestLimits {
  static const shortText = 160;
  static const synopsis = 2000;
  static const notes = 500;
  static const reason = 1000;
  static const url = 2048;

  static bool validTitleLength(String value) =>
      value.length >= 2 && value.length <= shortText;
  static bool validReasonLength(String value) =>
      value.length >= 10 && value.length <= reason;
  static bool validCount(int? value) =>
      value != null && value >= 0 && value <= 10000;
  static bool validYear(int? value, {RequestCategory? category}) {
    final earliest =
        category == RequestCategory.film || category?.readable == true
        ? 1800
        : 1900;
    return value == 0 || value != null && value >= earliest && value <= 2200;
  }
}

/// Validation and submit failures, kept as codes so the UI can localize them.
enum RequestError {
  title,
  reason,
  episodes,
  duration,
  year,
  unavailable,
  sendFailed,
}

class ContentRequest {
  final String id;
  final String requesterId;
  final String requesterName;
  final RequestCategory category;
  final String title;
  final String altTitle;
  final String poster;
  final RequestContentType type;
  final int count;
  final int year;
  final String genre;
  final String creator;
  final String releaseStatus;
  final String reason;
  final String synopsis, notes, rejectionReason, contentUrl, contentId;
  final List<RequestEvent> timeline;
  final int priorityScore, trendingScore;
  final RequestPriority priority;
  final RequestStatus status;
  final int progress;
  final int votes;
  final int commentCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ContentRequest({
    required this.id,
    required this.requesterId,
    this.requesterName = '',
    this.category = RequestCategory.anime,
    required this.title,
    this.altTitle = '',
    this.poster = '',
    this.type = RequestContentType.tv,
    this.count = 0,
    this.year = 0,
    this.genre = '',
    this.creator = '',
    this.releaseStatus = '',
    this.reason = '',
    this.synopsis = '',
    this.notes = '',
    this.rejectionReason = '',
    this.contentUrl = '',
    this.contentId = '',
    this.timeline = const [],
    this.priorityScore = 0,
    this.trendingScore = 0,
    this.priority = RequestPriority.normal,
    this.status = RequestStatus.pending,
    this.progress = 0,
    this.votes = 0,
    this.commentCount = 0,
    this.createdAt,
    this.updatedAt,
  });

  bool get isFilm => category == RequestCategory.film;
  bool get editable =>
      status == RequestStatus.pending || status == RequestStatus.underReview;
  bool get active => editable || status == RequestStatus.processing;

  bool matches(String normalizedQuery) =>
      normalizedQuery.isEmpty ||
      title.toLowerCase().contains(normalizedQuery) ||
      altTitle.toLowerCase().contains(normalizedQuery) ||
      genre.toLowerCase().contains(normalizedQuery) ||
      creator.toLowerCase().contains(normalizedQuery);

  factory ContentRequest.fromMap(Map<String, dynamic> data, String id) {
    int parseInt(dynamic raw) => raw is int ? raw : int.tryParse('$raw') ?? 0;

    String pick(List<String> keys) {
      for (final key in keys) {
        final value = data[key];
        if (value != null && value.toString().trim().isNotEmpty) {
          return value.toString();
        }
      }
      return '';
    }

    final category = switch (data['type']) {
      'series' => RequestCategory.series,
      'music' => RequestCategory.music,
      _ => RequestCategory.fromName(data['category']?.toString()),
    };
    final timeline = data['timeline'];
    final status = RequestStatus.fromName(data['status']?.toString());

    return ContentRequest(
      id: id,
      requesterId: pick(['requesterId', 'uid']),
      requesterName: (data['requesterName'] ?? '').toString(),
      category: category,
      title: (data['title'] ?? '').toString(),
      altTitle: pick(['altTitle', 'japaneseTitle']),
      poster: (data['poster'] ?? '').toString(),
      type: RequestContentType.fromName(
        data['type']?.toString(),
        category: category,
      ),
      count: parseInt(data['count'] ?? data['episodes']),
      year: parseInt(data['year']),
      genre: (data['genre'] ?? '').toString(),
      creator: pick(['creator', 'studio']),
      releaseStatus: pick(['releaseStatus', 'airingStatus']),
      reason: (data['reason'] ?? '').toString(),
      synopsis: pick(['synopsis', 'description']),
      notes: pick(['notes', 'note']),
      contentUrl: pick(['contentUrl', 'url']),
      contentId: pick(['contentId']),
      rejectionReason: pick(['rejectionReason', 'rejectReason']),
      timeline: timeline is List
          ? timeline
                .whereType<Map>()
                .map(RequestEvent.fromMap)
                .toList(growable: false)
          : const [],
      priorityScore: parseInt(data['priorityScore']),
      trendingScore: parseInt(data['trendingScore']),
      priority: RequestPriority.fromName(data['priority']?.toString()),
      status: status,
      progress: status == RequestStatus.completed
          ? 100
          : parseInt(data['progress']).clamp(0, 100),
      votes: parseInt(data['votes']).clamp(0, 0x7fffffff),
      commentCount: parseInt(data['commentCount']).clamp(0, 0x7fffffff),
      createdAt: _requestTime(data['createdAt']),
      updatedAt: _requestTime(data['updatedAt']),
    );
  }

  Map<String, dynamic> submissionFields() => {
    'category': category.name,
    'title': title.trim(),
    'altTitle': altTitle.trim(),
    'poster': poster,
    'type': type.name,
    'count': count,
    'year': year,
    'genre': genre.trim(),
    'creator': creator.trim(),
    'releaseStatus': releaseStatus,
    'reason': reason.trim(),
    'notes': notes.trim(),
    'synopsis': synopsis.trim(),
    'priority': priority.name,
  };

  Map<String, dynamic> toMap() {
    return {
      ...submissionFields(),
      'requesterId': requesterId,
      'requesterName': requesterName,
      'japaneseTitle': altTitle,
      'episodes': count,
      'studio': creator,
      'airingStatus': releaseStatus,
      'timeline': [for (final event in timeline) event.toMap()],
      'rejectionReason': rejectionReason,
      'contentUrl': contentUrl,
      if (contentId.isNotEmpty) 'contentId': contentId,
      'priorityScore': priorityScore,
      'trendingScore': trendingScore,
      'status': status.name,
      'progress': progress,
      'votes': votes,
      'commentCount': commentCount,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }
}

class RequestComment {
  /// Nesting past this level flattens: the "replying to" line carries the
  /// structure instead of an indent the phone has no room for.
  static const int maxDepth = 3;

  final String id;
  final String uid;
  final String nickname;
  final String avatar;
  final String text;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final String replyToId;
  final String replyToName;
  final String replyToText;

  /// Id of the top-level comment this one hangs under, empty for a root.
  /// Stored so a thread can be fetched without walking parents client-side.
  final String rootId;

  /// Distance from the root: 0 for a root, 1 for its direct reply, capped at
  /// [maxDepth].
  final int depth;

  final int replyCount;
  final int likeCount;
  final int shareCount;
  final bool deleted;
  final bool pinned;

  const RequestComment({
    required this.id,
    required this.uid,
    this.nickname = '',
    this.avatar = '',
    required this.text,
    this.createdAt,
    this.editedAt,
    this.replyToId = '',
    this.replyToName = '',
    this.replyToText = '',
    this.rootId = '',
    this.depth = 0,
    this.replyCount = 0,
    this.likeCount = 0,
    this.shareCount = 0,
    this.deleted = false,
    this.pinned = false,
  });

  bool get isReply => replyToId.isNotEmpty;
  bool get isEdited => editedAt != null;

  /// The thread this comment belongs to. Older documents predate [rootId], so
  /// a root falls back to its own id and an orphaned reply to its parent.
  String get threadId {
    if (rootId.isNotEmpty) return rootId;
    return isReply ? replyToId : id;
  }

  factory RequestComment.fromMap(Map<String, dynamic> data, String id) {
    int parseCount(dynamic raw) => raw is int ? raw : int.tryParse('$raw') ?? 0;

    final replyToId = (data['replyToId'] ?? '').toString();
    final storedDepth = parseCount(data['depth']);
    return RequestComment(
      id: id,
      uid: (data['uid'] ?? '').toString(),
      nickname: (data['nickname'] ?? 'Otaku').toString(),
      avatar: (data['avatar'] ?? '').toString(),
      text: (data['text'] ?? '').toString(),
      createdAt: _requestTime(data['createdAt']),
      editedAt: _requestTime(data['editedAt']),
      replyToId: replyToId,
      replyToName: (data['replyToName'] ?? '').toString(),
      replyToText: (data['replyToText'] ?? '').toString(),
      rootId: (data['rootId'] ?? '').toString(),
      // Documents written before the schema change carry no depth; infer the
      // minimum truthful value so they still lay out as replies.
      depth: storedDepth > 0
          ? storedDepth.clamp(0, maxDepth)
          : (replyToId.isEmpty ? 0 : 1),
      replyCount: parseCount(data['replyCount']),
      likeCount: parseCount(data['likeCount']),
      shareCount: parseCount(data['shareCount']),
      deleted: data['deleted'] == true,
      pinned: data['pinned'] == true,
    );
  }

  RequestComment copyWith({
    String? text,
    DateTime? editedAt,
    bool? deleted,
    bool? pinned,
    int? replyCount,
    int? likeCount,
    int? shareCount,
  }) {
    return RequestComment(
      id: id,
      uid: uid,
      nickname: nickname,
      avatar: avatar,
      text: text ?? this.text,
      createdAt: createdAt,
      editedAt: editedAt ?? this.editedAt,
      replyToId: replyToId,
      replyToName: replyToName,
      replyToText: replyToText,
      rootId: rootId,
      depth: depth,
      replyCount: replyCount ?? this.replyCount,
      likeCount: likeCount ?? this.likeCount,
      shareCount: shareCount ?? this.shareCount,
      deleted: deleted ?? this.deleted,
      pinned: pinned ?? this.pinned,
    );
  }
}

/// A root comment with its replies already flattened in display order, built
/// once per snapshot instead of re-walking the tree during layout.
class RequestThread {
  final RequestComment root;
  final List<RequestComment> replies;

  const RequestThread({required this.root, this.replies = const []});

  int get replyCount => replies.length;
  bool get hasReplies => replies.isNotEmpty;

  DateTime? get lastActivity {
    var latest = root.createdAt;
    for (final reply in replies) {
      final at = reply.createdAt;
      if (at == null) continue;
      if (latest == null || at.isAfter(latest)) latest = at;
    }
    return latest;
  }

  int get engagement {
    var total = root.likeCount + replies.length;
    for (final reply in replies) {
      total += reply.likeCount;
    }
    return total;
  }
}

enum RequestCommentSort {
  newest,
  oldest,
  top;

  String get wire => name;

  static RequestCommentSort fromName(String? name) =>
      RequestCommentSort.values.firstWhere(
        (s) => s.name == name,
        orElse: () => RequestCommentSort.newest,
      );
}
