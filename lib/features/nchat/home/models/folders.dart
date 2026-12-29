import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class FolderRule {
  FolderRule(NChatFolder folder, Iterable<String> filters)
    : included = folder.conversationIds.toSet(),
      excluded = folder.excludedConversationIds.toSet(),
      kinds = typesOf(folder.id, filters);
  final Set<String> included;
  final Set<String> excluded;
  final Set<String> kinds;

  static const types = ['direct', 'group', 'channel', 'community', 'clan'];
  static String label(String type, AppLocalizations loc) => switch (type) {
    'direct' => loc.homePersonal,
    'channel' => loc.novaInboxChannels,
    'group' => loc.novaInboxGroups,
    'community' => loc.homeCommunities,
    _ => loc.homeClans,
  };

  static Set<String> typesOf(String id, Iterable<String> filters) => {
    for (final entry in filters)
      if (entry.startsWith('$id:')) entry.substring(id.length + 1),
  };
  bool automatic(Conversation c) =>
      kinds.contains(c.isClanChat ? 'clan' : c.kind);
  bool matches(Conversation c) =>
      !excluded.contains(c.id) && (included.contains(c.id) || automatic(c));
}

/// Reorder only the visible slots. Hidden folders, archived pins and filtered
/// rooms stay in their original positions when the user drags a subset.
List<String> reorderVisible(
  Iterable<String> order,
  List<String> visible,
  int from,
  int to,
) {
  final selected = visible.toSet();
  final moved = List.of(visible);
  final id = moved.removeAt(from);
  moved.insert(to, id);
  var index = 0;
  return [
    for (final item in order) selected.contains(item) ? moved[index++] : item,
  ];
}
