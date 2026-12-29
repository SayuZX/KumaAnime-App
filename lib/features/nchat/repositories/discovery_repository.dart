import 'package:kumaanime/core/database/nova_store.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

typedef DiscoveryCursor = NovaRow;
typedef DiscoveryPage = ({
  List<Conversation> rooms,
  DiscoveryCursor? next,
  bool cached,
});

class DiscoveryRepository {
  DiscoveryRepository(this.uid, this.kind);

  final String uid;
  final String kind;
  static const pageSize = 24;
  static const interestLimit = 10;
  static const interestLength = 32;

  String get _key => 'nchatInterests:$uid';
  Box<dynamic> get _box => Hive.box(HiveBox.kumaanime.boxName);

  List<String> get interests =>
      (_box.get(_key) as List?)?.whereType<String>().toList(growable: false) ??
      const [];

  Future<void> saveInterests(List<String> topics) => _box.put(_key, topics);

  static List<String> parseInterests(String value) => value
      .split(RegExp(r'[,;\n]'))
      .map((topic) => topic.trim().toLowerCase())
      .where((topic) => topic.isNotEmpty)
      .toSet()
      .toList(growable: false);

  NovaQuery get _public => NovaStore.instance
      .collection('nchat_directory')
      .where('visibility', isEqualTo: 'public')
      .where('kind', isEqualTo: kind);

  Future<DiscoveryPage> fetch({
    DiscoveryCursor? after,
    List<String> topics = const [],
  }) async {
    var query = _public;
    if (topics.isNotEmpty) {
      query = query.where('interests', arrayContainsAny: topics);
    }
    var messages = query
        .orderBy('lastMessageAt', descending: true)
        .limit(pageSize);
    if (after != null) messages = messages.startAfterDocument(after);
    // A long-running group may have an active board but a quiet message feed.
    // Fold in a bounded board window once, keeping a single paging cursor.
    final pages = await Future.wait([
      messages.get(),
      if (after == null)
        query.orderBy('lastBoardAt', descending: true).limit(pageSize).get(),
    ]);
    final docs = pages.first.docs;
    return (
      rooms: _rooms(pages.expand((snapshot) => snapshot.docs)),
      next: docs.length == pageSize ? docs.last : null,
      cached: pages.any((snapshot) => snapshot.fromCache),
    );
  }

  Future<DiscoveryPage> search(String value) async {
    final folded = value.toLowerCase();
    final prefixes = {
      value,
      folded,
      '${folded[0].toUpperCase()}${folded.substring(1)}',
    };
    Future<NovaPage> prefix(
      String field,
      String text,
    ) => _public
        .orderBy(field)
        .startAt([text])
        .endAt(['$text\uf8ff'])
        .limit(pageSize)
        .get();
    final snapshots = await Future.wait([
      for (final text in prefixes) prefix('name', text),
      prefix('publicSlug', folded),
      _public
          .where('interests', arrayContains: folded)
          .orderBy('lastMessageAt', descending: true)
          .limit(pageSize)
          .get(),
    ]);
    return (
      rooms: _rooms(snapshots.expand((s) => s.docs)),
      next: null,
      cached: snapshots.any((s) => s.fromCache),
    );
  }

  List<Conversation> _rooms(Iterable<DiscoveryCursor> docs) {
    final seen = <String>{};
    return [
      for (final doc in docs)
        if (seen.add(doc.id)) Conversation.fromMap(doc.data(), doc.id),
    ];
  }
}
