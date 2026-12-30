import 'dart:convert';

const policyHost = 'nova.axiomcreative.xyz';
const requiredPolicies = {
  'privacy',
  'terms',
  'guidelines',
  'safety',
  'messages',
  'content',
  'copyright',
  'collection',
  'retention',
  'security',
  'location',
  'calls',
  'backup',
  'premium',
  'refunds',
  'deletion',
  'report',
  'appeals',
  'support',
};

typedef PolicySection = ({String id, String title, String body});
typedef PolicyChange = ({
  int version,
  DateTime updated,
  DateTime? effective,
  String change,
});

class PolicyDocument {
  PolicyDocument._(
    this.slug,
    this.group,
    this.title,
    this.summary,
    this.sections,
    this.history,
  );

  final String slug, group, title, summary;
  final List<PolicySection> sections;
  final List<PolicyChange> history;
  PolicyChange get current => history.first;

  Uri link(String language, String section) => Uri.https(
    policyHost,
    '${language == 'id' ? '/id' : ''}/$slug/',
  ).replace(fragment: section);
}

class PolicyCatalog {
  PolicyCatalog._(this.language, this.revision, this.groups, this.documents);

  final String language;
  final int revision;
  final Map<String, String> groups;
  final Map<String, PolicyDocument> documents;

  // A refresh is a complete snapshot. Never replace a readable translation
  // with another language, a partial upload or a truncated change history.
  factory PolicyCatalog.parse(String source, String language) {
    final data = _map(jsonDecode(source));
    if (data['language'] != language) throw const FormatException('language');
    final revision = _number(data['revision']);
    final groups = _map(data['groups'])
        .map((key, value) => MapEntry(_slug(key), _text(value)));
    final documents = <String, PolicyDocument>{};
    for (final entry in _map(data['documents']).entries) {
      final slug = _slug(entry.key);
      final doc = _map(entry.value);
      final group = _slug(doc['group']);
      if (!groups.containsKey(group)) throw const FormatException('group');
      final ids = <String>{};
      final sections = <PolicySection>[];
      for (final row in _rows(doc['sections'])) {
        final id = _slug(row['id']);
        if (!ids.add(id)) throw const FormatException('duplicate anchor');
        sections.add((
          id: id,
          title: _text(row['title']),
          body: _text(row['body']),
        ));
      }
      final history = <PolicyChange>[];
      for (final row in _rows(doc['history'])) {
        final version = _number(row['version']);
        final updated = _date(row['updated']);
        if (!row.containsKey('effective') ||
            history.isNotEmpty &&
                (version >= history.last.version ||
                    updated.isAfter(history.last.updated))) {
          throw const FormatException('history');
        }
        history.add((
          version: version,
          updated: updated,
          effective: row['effective'] == null ? null : _date(row['effective']),
          change: _text(row['change']),
        ));
      }
      documents[slug] = PolicyDocument._(
        slug,
        group,
        _text(doc['title']),
        _text(doc['summary']),
        List.unmodifiable(sections),
        List.unmodifiable(history),
      );
    }
    if (!requiredPolicies.every(documents.containsKey)) {
      throw const FormatException('incomplete catalog');
    }
    return PolicyCatalog._(
      language,
      revision,
      Map.unmodifiable(groups),
      Map.unmodifiable(documents),
    );
  }

  bool supersedes(PolicyCatalog other) {
    if (language != other.language || revision <= other.revision) return false;
    for (final previous in other.documents.values) {
      final next = documents[previous.slug];
      if (next == null || next.history.length < previous.history.length)
        return false;
      for (var i = 0; i < previous.history.length; i++) {
        if (next.history[next.history.length - i - 1] !=
            previous.history[previous.history.length - i - 1])
          return false;
      }
      if (next.current.version == previous.current.version &&
          (next.title != previous.title ||
              next.summary != previous.summary ||
              next.sections.length != previous.sections.length ||
              next.sections.indexed.any(
                (pair) => pair.$2 != previous.sections[pair.$1],
              ))) {
        return false;
      }
    }
    return true;
  }
}

Map<String, dynamic> _map(Object? value) => value is Map<String, dynamic>
    ? value
    : throw const FormatException('object');
Iterable<Map<String, dynamic>> _rows(Object? value) =>
    value is List && value.isNotEmpty
    ? value.map(_map)
    : throw const FormatException('list');
String _text(Object? value) => value is String && value.trim().isNotEmpty
    ? value
    : throw const FormatException('text');
int _number(Object? value) =>
    value is int && value > 0 ? value : throw const FormatException('number');
final _validSlug = RegExp(r'^[a-z][a-z0-9-]*$');
String _slug(Object? value) => value is String && _validSlug.hasMatch(value)
    ? value
    : throw const FormatException('slug');
DateTime _date(Object? value) {
  final input = _text(value);
  final date = DateTime.parse(input);
  if (date.toIso8601String().split('T').first != input) {
    throw const FormatException('date');
  }
  return date;
}
