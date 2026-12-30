import 'package:kumaanime/core/messages/messageModels.dart';

class NChatAttachSubtype {
  static const String location = 'location';
  static const String poll = 'poll';
  static const String checklist = 'checklist';
  static const String share = 'share';
}

Map<String, dynamic> _asMap(dynamic raw) {
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return const {};
}

List<String> _asStringList(dynamic raw) {
  if (raw is List) {
    return raw.map((e) => e.toString()).toList(growable: false);
  }
  return const [];
}

double? _asDouble(dynamic raw) => switch (raw) {
  num value => value.toDouble(),
  String value => double.tryParse(value),
  _ => null,
};

int _asInt(dynamic raw) {
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw) ?? 0;
  return 0;
}

String _asString(dynamic raw) => raw == null ? '' : raw.toString();

Map<String, List<String>> _asStringListMap(dynamic raw) {
  final out = <String, List<String>>{};
  _asMap(raw).forEach((key, value) {
    out[key] = _asStringList(value);
  });
  return out;
}

class NChatLocationData {
  const NChatLocationData({
    required this.latitude,
    required this.longitude,
    this.name = '',
    this.address = '',
    this.accuracy,
  });

  final double latitude;
  final double longitude;
  final double? accuracy;
  final String name;
  final String address;

  bool get isValid =>
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180 &&
      (accuracy == null || (accuracy! >= 0 && accuracy! <= 100000));

  String get coordinateLabel =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  String get geoUri =>
      'geo:$latitude,$longitude?q=$latitude,$longitude${name.isEmpty ? '' : '(${Uri.encodeComponent(name)})'}';

  String get webUri =>
      'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude';

  Map<String, dynamic> toMap() => {
    'lat': latitude,
    'lng': longitude,
    if (accuracy != null) 'accuracy': accuracy,
    if (name.isNotEmpty) 'name': name,
    if (address.isNotEmpty) 'address': address,
  };

  static NChatLocationData? fromRaw(dynamic raw) {
    final map = _asMap(raw);
    if (map.isEmpty) return null;
    final lat = _asDouble(map['lat']);
    final lng = _asDouble(map['lng']);
    if (lat == null || lng == null) return null;
    final data = NChatLocationData(
      latitude: lat,
      longitude: lng,
      accuracy: _asDouble(map['accuracy']),
      name: _asString(map['name']),
      address: _asString(map['address']),
    );
    return data.isValid ? data : null;
  }
}

class NChatPollData {
  const NChatPollData({
    required this.question,
    required this.options,
    this.multiple = false,
    this.anonymous = true,
    this.quiz = false,
    this.correct = -1,
    this.closed = false,
    this.votes = const {},
    this.counts = const [],
    this.voters = 0,
  });

  final String question;
  final List<String> options;
  final bool multiple;
  final bool anonymous;
  final bool quiz;
  final int correct;
  final bool closed;

  final Map<String, List<String>> votes;

  final List<int> counts;
  final int voters;
  bool get hasTallies => counts.isNotEmpty && counts.length == options.length;
  int get voterCount =>
      hasTallies ? voters : votes.values.where((v) => v.isNotEmpty).length;

  NChatPollData withPicks(String uid, List<String> picks) => NChatPollData(
    question: question,
    options: options,
    multiple: multiple,
    anonymous: anonymous,
    quiz: quiz,
    correct: correct,
    closed: closed,
    counts: counts,
    voters: voters,
    votes: {uid: picks},
  );

  int countFor(int index) {
    if (hasTallies)
      return index >= 0 && index < counts.length ? counts[index] : 0;
    var total = 0;
    for (final picks in votes.values) {
      if (picks.contains('$index')) total++;
    }
    return total;
  }

  double shareFor(int index) {
    final voters = voterCount;
    if (voters == 0) return 0;
    return countFor(index) / voters;
  }

  List<String> myPicks(String uid) => votes[uid] ?? const [];

  bool hasVoted(String uid) => myPicks(uid).isNotEmpty;

  bool isPicked(String uid, int index) => myPicks(uid).contains('$index');

  bool revealsResultsTo(String uid) => closed || hasVoted(uid);

  Map<String, dynamic> toMap() => {
    'question': question,
    'options': options,
    'multiple': multiple,
    'anonymous': anonymous,
    'quiz': quiz,
    if (quiz) 'correct': correct,
    'closed': closed,
  };

  static NChatPollData? fromRaw(dynamic raw, dynamic rawVotes) {
    final map = _asMap(raw);
    if (map.isEmpty) return null;
    final options = _asStringList(map['options']);
    if (options.length < 2) return null;
    return NChatPollData(
      question: _asString(map['question']),
      options: options,
      multiple: map['multiple'] == true,
      anonymous: map['anonymous'] != false,
      quiz: map['quiz'] == true,
      correct: map['correct'] == null ? -1 : _asInt(map['correct']),
      closed: map['closed'] == true,
      votes: _asStringListMap(rawVotes),
      counts: map['counts'] is List
          ? (map['counts'] as List).map(_asInt).toList(growable: false)
          : const [],
      voters: _asInt(map['voters']),
    );
  }
}

class NChatChecklistTask {
  const NChatChecklistTask({required this.id, required this.text});

  final String id;
  final String text;

  Map<String, dynamic> toMap() => {'id': id, 'text': text};

  static NChatChecklistTask? fromRaw(dynamic raw) {
    final map = _asMap(raw);
    final id = _asString(map['id']).trim();
    final text = _asString(map['text']).trim();
    if (id.isEmpty || text.isEmpty) return null;
    return NChatChecklistTask(id: id, text: text);
  }
}

class NChatChecklistData {
  const NChatChecklistData({
    required this.title,
    required this.tasks,
    this.othersCanMark = true,
    this.done = const {},
  });

  final String title;
  final List<NChatChecklistTask> tasks;
  final bool othersCanMark;

  final Map<String, List<String>> done;

  int get doneCount => tasks.where((t) => isDone(t.id)).length;

  bool isDone(String taskId) => done.values.any((ids) => ids.contains(taskId));

  String doneBy(String taskId) {
    for (final entry in done.entries) {
      if (entry.value.contains(taskId)) return entry.key;
    }
    return '';
  }

  Map<String, dynamic> toMap() => {
    'title': title,
    'tasks': tasks.map((t) => t.toMap()).toList(),
    'othersCanMark': othersCanMark,
  };

  static NChatChecklistData? fromRaw(dynamic raw, dynamic rawDone) {
    final map = _asMap(raw);
    if (map.isEmpty) return null;
    final tasks = <NChatChecklistTask>[];
    final rawTasks = map['tasks'];
    if (rawTasks is List) {
      for (final entry in rawTasks) {
        final task = NChatChecklistTask.fromRaw(entry);
        if (task != null) tasks.add(task);
      }
    }
    if (tasks.isEmpty) return null;
    return NChatChecklistData(
      title: _asString(map['title']),
      tasks: tasks,
      othersCanMark: map['othersCanMark'] != false,
      done: _asStringListMap(rawDone),
    );
  }
}

enum NChatShareKind {
  anime,
  film,
  article,
  episode,
  song,
  playlist,
  profile,
  community,
}

class NChatShareData {
  const NChatShareData({
    required this.kind,
    required this.refId,
    required this.title,
    this.subtitle = '',
    this.poster = '',
    this.source = '',
    this.series = false,
  });

  final NChatShareKind kind;

  final String refId;
  final String title;
  final String subtitle;
  final String poster;

  final String source;
  final bool series;

  bool get isAnime => kind == NChatShareKind.anime;

  bool get isArticle => kind == NChatShareKind.article;

  int get animeId => int.tryParse(refId) ?? 0;

  Map<String, dynamic> toMap() => {
    'kind': kind.name,
    'refId': refId,
    'title': title,
    if (subtitle.isNotEmpty) 'subtitle': subtitle,
    if (poster.isNotEmpty) 'poster': poster,
    if (source.isNotEmpty) 'source': source,
    if (series) 'series': true,
  };

  static NChatShareData? fromRaw(dynamic raw) {
    final map = _asMap(raw);
    if (map.isEmpty) return null;
    final refId = _asString(map['refId']).trim();
    final title = _asString(map['title']).trim();
    if (refId.isEmpty || title.isEmpty) return null;
    final rawKind = _asString(map['kind']);
    final kind = NChatShareKind.values.firstWhere(
      (value) => value.name == rawKind,
      orElse: () => NChatShareKind.anime,
    );
    return NChatShareData(
      kind: kind,
      refId: refId,
      title: title,
      subtitle: _asString(map['subtitle']),
      poster: _asString(map['poster']),
      source: _asString(map['source']),
      series: map['series'] == true,
    );
  }
}

String nchatAttachSubtypeOf(ChatMessage message) =>
    _asString(message.extras['subtype']).trim().toLowerCase();

NChatLocationData? nchatLocationOf(ChatMessage message) {
  if (message.deleted) return null;
  return NChatLocationData.fromRaw(message.extras['location']);
}

NChatPollData? nchatPollOf(ChatMessage message) {
  if (message.deleted) return null;
  return NChatPollData.fromRaw(
    message.extras['poll'],
    message.extras['pollVotes'],
  );
}

NChatChecklistData? nchatChecklistOf(ChatMessage message) {
  if (message.deleted) return null;
  return NChatChecklistData.fromRaw(
    message.extras['checklist'],
    message.extras['checklistDone'],
  );
}

NChatShareData? nchatShareOf(ChatMessage message) {
  if (message.deleted) return null;
  return NChatShareData.fromRaw(message.extras['share']);
}
