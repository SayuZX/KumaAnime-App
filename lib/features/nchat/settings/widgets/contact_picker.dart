import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

class VisibilityContacts extends StatefulWidget {
  const VisibilityContacts({
    required this.title,
    required this.initial,
    super.key,
  });
  final String title;
  final List<String> initial;
  @override
  State<VisibilityContacts> createState() => _VisibilityContactsState();
}

class _VisibilityContactsState extends State<VisibilityContacts> {
  final chat = ChatService.instance;
  late final owner = chat.uid;
  late final selected = widget.initial.toSet();
  final cards = <String, Map<String, String>>{};
  String query = '';
  int generation = 0;
  bool loading = true, failed = false;
  @override
  void initState() {
    super.initState();
    unawaited(_refresh(''));
  }

  Future<void> _refresh(String next) async {
    final revision = ++generation;
    if (!mounted || chat.uid != owner) return;
    setState(() {
      loading = true;
      failed = false;
      query = next.trim();
    });
    try {
      final rows = query.isEmpty
          ? await chat.contacts(limit: 200)
          : await chat.searchUsers(query);
      if (!mounted || revision != generation || chat.uid != owner) return;
      cards.removeWhere((uid, _) => !selected.contains(uid));
      for (final card in rows) {
        final uid = card['uid'];
        if (uid != null && uid != owner) cards[uid] = card;
      }
      setState(() => loading = false);
    } on Exception {
      if (mounted && generation == revision)
        setState(() {
          loading = false;
          failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ids = {...selected, ...cards.keys}.toList();
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: NChatSettingsBar(
        title: widget.title,
        onSave: () => Navigator.pop(context, selected.toList()),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: AppSpacing.cardInsets,
              child: Text(l.nsSelectHint, style: AppTypography.bodySub),
            ),
            AppSearchField(
              hint: l.nsContactSearch,
              onChanged: _refresh,
              debounce: const Duration(milliseconds: 280),
            ),
            if (loading) const LinearProgressIndicator(),
            if (failed)
              TextButton(
                onPressed: () => _refresh(query),
                child: Text(l.ncActionFailed),
              ),
            if (ids.isEmpty && !loading && !failed)
              Padding(
                padding: AppSpacing.cardInsets,
                child: Text(l.nsNoContacts),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: ids.length,
                itemBuilder: (context, index) {
                  final uid = ids[index];
                  final row = cards[uid];
                  final checked = selected.contains(uid);
                  return CheckboxListTile(
                    key: ValueKey(uid),
                    value: checked,
                    title: Text(row?['nickname'] ?? uid),
                    subtitle: row == null ? null : Text(uid),
                    onChanged: !checked && selected.length >= 500
                        ? null
                        : (value) => setState(() {
                            if (value == true) {
                              selected.add(uid);
                            } else {
                              selected.remove(uid);
                            }
                          }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
