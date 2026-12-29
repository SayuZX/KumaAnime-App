import 'package:intl/intl.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:material_ui/material_ui.dart';

class RoomSearch extends StatefulWidget {
  const RoomSearch({super.key, required this.search});

  final Future<({List<ChatMessage> rows, ChatCursor? next})> Function(
    String,
    ChatCursor?,
  )
  search;

  @override
  State<RoomSearch> createState() => _RoomSearchState();
}

class _RoomSearchState extends State<RoomSearch> {
  final _rows = <ChatMessage>[];
  String _query = '';
  ChatCursor? _next;
  int _generation = 0;
  bool _busy = false;
  bool _failed = false;

  void _reset(String query) {
    _generation++;
    _rows.clear();
    _query = query;
    _next = null;
    _failed = false;
    _busy = false;
  }

  Future<void> _load() async {
    if (_busy || _query.isEmpty) return;
    final generation = _generation;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final page = await widget.search(_query, _next);
      if (!mounted || generation != _generation) return;
      setState(() {
        _next = page.next;
        _rows.addAll(page.rows);
        _busy = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      Logs.messages.log('Message search failed: ${error.runtimeType}');
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final stamp = DateFormat.yMMMd(loc.localeName).add_Hm();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .6,
      child: Column(
        children: [
          AppSearchField(
            compact: true,
            hint: loc.msgSearchMessagesHint,
            autofocus: true,
            margin: EdgeInsets.zero,
            debounce: Duration.zero,
            onChanged: (_) {
              if (_query.isNotEmpty) setState(() => _reset(''));
            },
            onSubmitted: (query) {
              if (query.trim().isEmpty) return;
              _reset(query.trim());
              _load();
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: ListView.builder(
              key: ValueKey(_generation),
              primary: false,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: _rows.length + 1,
              itemBuilder: (context, index) {
                if (index == _rows.length) {
                  if (_busy || _failed || _next != null) {
                    return Column(
                      children: [
                        if (_failed)
                          Text(
                            loc.ncChatSyncFailed,
                            style: colors.typography.bodySub,
                          ),
                        if (!_busy && !_failed && _rows.isEmpty)
                          Text(
                            loc.msgSearchNoResults,
                            style: colors.typography.bodySub,
                          ),
                        AppButton.subtle(
                          label: _failed ? loc.retry : loc.loadMore,
                          loading: _busy,
                          onPressed: _busy ? null : _load,
                        ),
                      ],
                    );
                  }
                  if (_rows.isNotEmpty) return const SizedBox.shrink();
                  return Center(
                    child: Text(
                      _query.isEmpty ? loc.msgSearchPrompt : loc.ncNoResults,
                      style: colors.typography.bodySub,
                    ),
                  );
                }
                final message = _rows[index];
                final file = nchatFileNameOf(message);
                return ListTile(
                  dense: true,
                  onTap: () => Navigator.of(context).pop(message.id),
                  title: Text(
                    file.isEmpty ? nchatStripFormatting(message.text) : file,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: colors.typography.body,
                  ),
                  subtitle: message.createdAt == null
                      ? null
                      : Text(
                          stamp.format(message.createdAt!.toLocal()),
                          style: colors.typography.caption,
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
