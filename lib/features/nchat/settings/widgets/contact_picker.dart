import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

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
  final _search = TextEditingController();
  String query = '';
  int generation = 0;
  bool loading = true;
  Object? failure;
  @override
  void initState() {
    super.initState();
    unawaited(_refresh(''));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh(String next) async {
    final revision = ++generation;
    if (!mounted || chat.uid != owner) return;
    setState(() {
      loading = true;
      failure = null;
      query = next.trim();
    });
    try {
      if (owner == null) {
        throw FirebaseException(plugin: 'nchat', code: 'unauthenticated');
      }
      final rows = query.isEmpty
          ? await chat.contacts(limit: 200)
          : await chat.searchUsers(query, throwOnError: true);
      if (!mounted || revision != generation || chat.uid != owner) return;
      cards.removeWhere((uid, _) => !selected.contains(uid));
      for (final card in rows) {
        final uid = card['uid'];
        if (uid != null && uid != owner) cards[uid] = card;
      }
      setState(() => loading = false);
    } on HiveError catch (error) {
      _failed(revision, error);
    } on Exception catch (error) {
      _failed(revision, error);
    }
  }

  void _failed(int revision, Object error) {
    if (!mounted || generation != revision || chat.uid != owner) return;
    setState(() {
      loading = false;
      failure = error;
    });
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
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: ids.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                children: [
                  Padding(
                    padding: AppSpacing.cardInsets,
                    child: Text(
                      '${l.nsSelectHint} ${l.setupContacts}',
                      style: AppTypography.bodySub,
                    ),
                  ),
                  AppSearchField(
                    controller: _search,
                    hint: l.nsContactSearch,
                    onChanged: _refresh,
                    debounce: const Duration(milliseconds: 280),
                  ),
                  NovaSyncIndicator(
                    syncing: loading,
                    error: failure,
                    fallback: l.nsContactsFailed,
                    onRetry: () => _refresh(query),
                  ),
                  if (ids.isEmpty && !loading && failure == null)
                    Padding(
                      padding: AppSpacing.cardInsets,
                      child: Text(l.nsNoContacts),
                    ),
                ],
              );
            }
            final uid = ids[index - 1];
            final row = cards[uid];
            final checked = selected.contains(uid);
            return CheckboxListTile(
              key: ValueKey(uid),
              value: checked,
              title: NovaIdentityName(
                uid: uid,
                verified: row?['verified'] == 'true',
                child: Text(row?['nickname'] ?? uid, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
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
    );
  }
}
