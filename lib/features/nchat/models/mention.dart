import 'package:flutter/services.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';

/// A token is resolved only against the current room's canonical usernames.
/// Display names are searchable but are neither unique nor stable identifiers.
class MentionDirectory {
  const MentionDirectory._(this.byHandle, this._cards);

  static const empty = MentionDirectory._({}, {});
  final Map<String, String> byHandle;
  final Map<String, Map<String, String>> _cards;

  factory MentionDirectory(Map<String, Map<String, String>> cards) {
    final handles = <String, String>{};
    for (final entry in cards.entries) {
      final raw = (entry.value['username'] ?? '').trim().toLowerCase();
      final handle = raw.startsWith('@') ? raw.substring(1) : raw;
      if (handle.length < UsernamePolicy.minLength ||
          handle.length > UsernamePolicy.maxLength ||
          !_valid.hasMatch(handle))
        continue;
      handles.update(handle, (_) => '', ifAbsent: () => entry.key);
    }
    handles.removeWhere((_, uid) => uid.isEmpty);
    return MentionDirectory._(handles, cards);
  }

  static final _valid = RegExp(r'^[a-z0-9._]+$');

  Iterable<MentionCandidate> matches(String query, String myUid) sync* {
    for (final entry in byHandle.entries) {
      if (entry.value == myUid) continue;
      final card = _cards[entry.value]!;
      final name = card['nickname']?.trim() ?? '';
      if (!entry.key.contains(query) && !name.toLowerCase().contains(query)) {
        continue;
      }
      yield (
        uid: entry.value,
        handle: entry.key,
        name: name.isEmpty ? entry.key : name,
        avatar: card['avatar'] ?? '',
      );
    }
  }
}

typedef MentionCandidate = ({
  String uid,
  String handle,
  String name,
  String avatar,
});

class MentionToken {
  const MentionToken._(this.start, this.end, this.query);

  final int start;
  final int end;
  final String query;

  // Don't offer completions in email addresses, paths, or other handles.
  static final pattern = RegExp(
    r'(?<![\p{L}\p{N}_./@+\-=])@([a-zA-Z0-9._]*)',
    unicode: true,
  );

  static MentionToken? at(TextEditingValue value) {
    final caret = value.selection.end;
    final text = value.text;
    if (!value.selection.isCollapsed || caret <= 0 || caret > text.length) {
      return null;
    }
    final start = text.lastIndexOf('@', caret - 1);
    if (start < 0 || caret - start > UsernamePolicy.maxLength + 1) return null;
    final match = pattern.matchAsPrefix(text, start);
    if (match == null || caret > match.end) return null;
    var end = match.end;
    while (end > caret && text[end - 1] == '.') {
      end--;
    }
    return MentionToken._(
      start,
      end,
      text.substring(start + 1, caret).toLowerCase(),
    );
  }

  TextEditingValue complete(String text, String handle) {
    final trailing = end == text.length ? ' ' : '';
    final insert = '@$handle$trailing';
    final skipSpace = end < text.length && text[end] == ' ';
    return TextEditingValue(
      text: text.replaceRange(start, end, insert),
      selection: TextSelection.collapsed(
        offset: start + insert.length + (skipSpace ? 1 : 0),
      ),
    );
  }
}
