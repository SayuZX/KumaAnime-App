import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/settingsRegistry.dart';
import 'package:material_ui/material_ui.dart';

/// Index titles and preference labels once, not during individual keystrokes.
class SettingsSearch {
  SettingsSearch({
    required AppLocalizations locale,
    required SettingsAccess access,
    required bool android,
    required bool subscription,
  }) {
    List<SettingsGroup> groups(AppLocalizations l) => buildSettingsGroups(
      l,
      access: access,
      android: android,
      subscription: subscription,
    );
    final local = groups(locale);
    final alternate = groups(
      lookupAppLocalizations(
        locale.localeName == 'id' ? const Locale('en') : const Locale('id'),
      ),
    );
    _index = [
      for (var i = 0; i < local.length; i++)
        _GroupIndex(local[i], alternate[i]),
    ];
    home = [
      for (final group in local)
        SettingsGroup(group.title, [
          for (final entry in group.entries)
            if (!entry.searchOnly) entry,
        ]),
    ];
  }

  late final List<_GroupIndex> _index;
  late final List<SettingsGroup> home;

  SettingsEntry entry(SettingsTarget target) => _index
      .expand((group) => group.entries)
      .firstWhere((e) => e.entry.target == target)
      .entry;

  static final _spaces = RegExp(r'\s+');
  static String normalize(String text) =>
      text.trim().toLowerCase().replaceAll(_spaces, ' ');

  List<SettingsGroup> results(String input) {
    final query = normalize(input);
    if (query.isEmpty) return home;
    final words = query.split(' ');
    final results = <SettingsGroup>[];
    for (final group in _index) {
      final matches = <SettingsEntry>[];
      for (final candidate in group.entries) {
        final match = candidate.match(words, query);
        if (match != null) matches.add(match);
      }
      if (matches.isNotEmpty) results.add(SettingsGroup(group.title, matches));
    }
    return results;
  }
}

class _GroupIndex {
  _GroupIndex(SettingsGroup group, SettingsGroup other)
    : title = group.title,
      entries = [
        for (var i = 0; i < group.entries.length; i++)
          _EntryIndex(
            group.entries[i],
            other.entries[i],
            '${group.title} ${other.title}',
          ),
      ];
  final String title;
  final List<_EntryIndex> entries;
}

class _EntryIndex {
  _EntryIndex(this.entry, SettingsEntry other, String group)
    : assert(entry.target == other.target),
      labels = [
        for (var i = 0; i < entry.terms.length; i++)
          if (entry.terms[i] != other.terms[i])
            (
              entry.terms[i],
              SettingsSearch.normalize('${entry.terms[i]} ${other.terms[i]}'),
            ),
      ],
      text = SettingsSearch.normalize(
        [
          group,
          for (final item in [entry, other]) ...[
            item.title,
            if (item.target != SettingsTarget.login && item.description != null)
              item.description!,
            ...item.terms,
          ],
        ].join(' '),
      );

  final SettingsEntry entry;
  final String text;
  final List<(String, String)> labels;

  SettingsEntry? match(List<String> words, String query) {
    if (!words.every(text.contains)) return null;
    if (!entry.title.toLowerCase().contains(query)) {
      for (final (label, index) in labels) {
        if (label != entry.title && words.every(index.contains)) {
          return SettingsEntry(
            entry.target,
            entry.icon,
            entry.tone,
            entry.title,
            description: label,
          );
        }
      }
    }
    return entry;
  }
}
