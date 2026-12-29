import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/repositories/discovery_repository.dart';

/// Recency decays daily; audience size matters without permanently promoting
/// the largest room. A board post can be more recent than the last message.
List<Conversation> rankPublicSpaces(
  Iterable<Conversation> candidates, {
  required String uid,
  required String kind,
  required DateTime now,
  Set<String> interests = const {},
}) {
  final ranked =
      <String, ({Conversation room, int matches, double activity})>{};
  for (final room in candidates) {
    if (room.kind != kind ||
        room.visibility != 'public' ||
        room.isClanChat ||
        room.participants.contains(uid))
      continue;
    final matches = interests.isEmpty
        ? 0
        : room.interests
              .map((s) => s.toLowerCase())
              .toSet()
              .where(interests.contains)
              .length;
    if (interests.isNotEmpty && matches == 0) continue;
    var latest = room.lastMessageAt;
    final board = room.lastBoardAt;
    if (board != null && (latest == null || board.isAfter(latest)))
      latest = board;
    final age = latest == null
        ? double.infinity
        : math.max(0, now.difference(latest).inMinutes) / 1440;
    final reach = math.max(0, room.subscriberCount);
    ranked[room.id] = (
      room: room,
      matches: matches,
      activity: math.log(2 + reach) / (1 + age),
    );
  }
  final list = ranked.values.toList(growable: false)
    ..sort((a, b) {
      final relevance = b.matches.compareTo(a.matches);
      if (relevance != 0) return relevance;
      final recent = b.activity.compareTo(a.activity);
      return recent != 0 ? recent : a.room.id.compareTo(b.room.id);
    });
  return [for (final item in list) item.room];
}

class DiscoveryController extends ChangeNotifier {
  DiscoveryController(this.repository) : topics = repository.interests;
  final DiscoveryRepository repository;
  List<String> topics;
  List<Conversation> rooms = const [];
  String _query = '';
  bool recommended = false;
  bool busy = false;
  bool failed = false;
  bool cached = false;
  bool _active = false;
  bool _loaded = false;
  DiscoveryCursor? _after;
  int _epoch = 0;
  Timer? _debounce;

  bool get hasMore => _after != null;

  void update(String query, {required bool active}) {
    if (_active == active && query == _query) return;
    _active = active;
    final changed = query != _query;
    _query = query;
    if (changed) _clear();
    if (!active) {
      _epoch++;
      _debounce?.cancel();
      busy = false;
      return;
    }
    if (_loaded) return;
    if (query.isEmpty) {
      load();
    } else {
      busy = true;
      _debounce = Timer(const Duration(milliseconds: 350), load);
    }
  }

  void _clear() {
    _debounce?.cancel();
    _epoch++;
    rooms = const [];
    _after = null;
    busy = failed = cached = _loaded = false;
  }

  void select(bool personalized) {
    recommended = personalized;
    _clear();
    load();
  }

  Future<void> save(List<String> interests) async {
    await repository.saveInterests(interests);
    if (!_active || ChatService.instance.uid != repository.uid) return;
    topics = interests;
    select(topics.isNotEmpty);
  }

  Future<void> load({bool refresh = false}) async {
    if (!_active || ChatService.instance.uid != repository.uid) return;
    final epoch = ++_epoch;
    final after = refresh ? null : _after;
    final personalized = recommended && _query.isEmpty;
    busy = true;
    failed = false;
    notifyListeners();
    try {
      final page = _query.isEmpty
          ? await repository.fetch(
              after: after,
              topics: personalized ? topics : const [],
            )
          : await repository.search(_query);
      if (epoch != _epoch || ChatService.instance.uid != repository.uid) return;
      cached = page.cached;
      _after = page.next;
      rooms = rankPublicSpaces(
        after == null ? page.rooms : rooms.followedBy(page.rooms),
        uid: repository.uid,
        kind: repository.kind,
        interests: personalized ? topics.toSet() : const {},
        now: DateTime.now(),
      );
      _loaded = true;
    } on Exception {
      if (epoch != _epoch) return;
      failed = true;
    }
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _active = false;
    _epoch++;
    _debounce?.cancel();
    super.dispose();
  }
}
