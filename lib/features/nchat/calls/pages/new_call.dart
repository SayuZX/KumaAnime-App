import 'dart:async';

import 'package:collection/collection.dart' show IterableEquality;
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:material_ui/material_ui.dart';

import '../history/call_history.dart';
import 'call_actions.dart';
import 'call_display.dart';

typedef _Contact = ({
  String uid,
  String id,
  String name,
  Map<String, String> card,
});

class NewCall extends StatefulWidget {
  const NewCall({super.key, required this.history});
  final CallHistory history;

  @override
  State<NewCall> createState() => _NewCallState();
}

class _NewCallState extends State<NewCall> {
  final _chat = ChatService.instance;
  late final _actions = CallActions(widget.history.owner);
  final _cards = <String, Map<String, String>>{};
  final _pending = <String>{};
  Map<String, String> _rooms = const {};
  Map<String, Map<String, String>> _friends = const {};
  List<Map<String, String>> _found = const [];
  StreamSubscription<List<Conversation>>? _inbox;
  StreamSubscription<FriendWindow>? _contacts;
  Timer? _debounce;
  String _query = '';
  bool _loading = true;
  Timer? _initialTimeout;
  bool _searching = false;
  bool _searchFailed = false;
  bool _contactsFailed = false;
  bool _inboxFailed = false;
  int _revision = 0;

  bool get _active => mounted && widget.history.valid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = NChatPerformance.active(context);
    if (visible == _visible) return;
    _visible = visible;
    if (!visible) {
      _stop();
      return;
    }
    _watch();
    if (_searching) _search(_lastSearch);
  }

  bool _visible = false;
  String _lastSearch = '';

  void _stop() {
    _revision++;
    _debounce?.cancel();
    _initialTimeout?.cancel();
    unawaited(_inbox?.cancel());
    unawaited(_contacts?.cancel());
    _inbox = null;
    _contacts = null;
  }

  @override
  void dispose() {
    _stop();
    _actions.dispose();
    super.dispose();
  }

  void _watch() {
    _initialTimeout?.cancel();
    _initialTimeout = Timer(const Duration(seconds: 10), () {
      if (_active && _loading) {
        setState(() {
          _loading = false;
          _inboxFailed = true;
        });
      }
    });
    unawaited(_inbox?.cancel());
    unawaited(_contacts?.cancel());
    _contacts = SocialService.instance
        .watchFriends(status: 'accepted', limit: 40)
        .listen(
          (page) {
            if (!_active) return;
            setState(() {
              _contactsFailed = false;
              _loading = false;
              _friends = {
                for (final friend in page.items)
                  friend.uid: {
                    'uid': friend.uid,
                    'nickname': friend.nickname,
                    'username': friend.username,
                    'avatar': friend.avatar,
                  },
              };
            });
          },
          onError: (Object error) {
            if (!_active) return;
            setState(() {
              _contactsFailed = true;
              _loading = false;
            });
          },
        );
    _inbox = _chat.watchConversations().listen(
      (rooms) {
        if (!_active) return;
        final direct = <String, String>{};
        for (final room in rooms) {
          if (room.kind != 'direct') continue;
          final peer = room.otherParticipant(widget.history.owner);
          if (!callablePeer(widget.history.owner, peer) ||
              _chat.ignored.contains(peer))
            continue;
          if (direct.length < 40 || widget.history.favorite(room.id))
            direct[peer] = room.id;
        }
        if (!_loading && !_inboxFailed &&
            const IterableEquality<String>().equals(_rooms.keys, direct.keys) &&
            const IterableEquality<String>().equals(_rooms.values, direct.values) &&
            direct.keys.every((uid) => _cards.containsKey(uid) || _pending.contains(uid))) {
          return;
        }
        setState(() {
          _rooms = direct;
          _inboxFailed = false;
          if (direct.isEmpty) _loading = false;
        });
        unawaited(_resolve(direct.keys));
      },
      onError: (Object error) {
        if (!_active) return;
        setState(() {
          _inboxFailed = true;
          _loading = false;
        });
      },
    );
  }

  Future<void> _resolve(Iterable<String> peers) async {
    final missing = peers
        .where((peer) => !_cards.containsKey(peer) && _pending.add(peer))
        .toList();
    if (missing.isEmpty) {
      if (_loading && _pending.isEmpty) setState(() => _loading = false);
      return;
    }
    final cards = await _chat.peerCards(missing);
    _pending.removeAll(missing);
    if (!_active) return;
    setState(() {
      _cards.addAll(cards);
      _loading = false;
    });
  }

  void _search(String text) {
    _lastSearch = text;
    _debounce?.cancel();
    final revision = ++_revision;
    final query = text.trim().replaceFirst(RegExp(r'^@'), '');
    setState(() {
      _query = query.toLowerCase();
      _found = const [];
      _searchFailed = false;
      _searching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    _debounce = Timer(
      Duration(milliseconds: widget.history.saveData ? 500 : 280),
      () async {
        if (!_active) return;
        try {
          final results = await _chat.searchUsers(query, throwOnError: true);
          if (!_active || revision != _revision) return;
          setState(() {
            _found = results;
            _searching = false;
          });
        } on FirebaseException {
          if (!_active || revision != _revision) return;
          setState(() {
            _searchFailed = true;
            _searching = false;
          });
        }
      },
    );
  }

  List<_Contact> _people(AppLocalizations loc) {
    final history = widget.history;
    final favorite = <_Contact>[];
    final others = <_Contact>[];
    final candidates = <String, Map<String, String>>{
      for (final row in history.records.reversed)
        if (row.peer.isNotEmpty) row.peer: history.card(row),
      ..._friends,
      for (final peer in _rooms.keys)
        if (_cards[peer] case final card?) peer: card,
      for (final card in _found) card['uid']!: card,
    };
    for (final entry in candidates.entries) {
      final peer = entry.key;
      if (!callablePeer(history.owner, peer) || _chat.ignored.contains(peer))
        continue;
      final card = entry.value;
      final id = _rooms[peer] ?? _chat.conversationIdWith(peer);
      final alias = history.nickname(id);
      final name = card['nickname']?.trim() ?? '';
      final username = card['username'] ?? '';
      if (_query.isNotEmpty &&
          !name.toLowerCase().contains(_query) &&
          !alias.toLowerCase().contains(_query) &&
          !username.toLowerCase().contains(_query)) {
        continue;
      }
      final display = alias.isNotEmpty
          ? alias
          : name.isNotEmpty
          ? name
          : username;
      (history.favorite(id) ? favorite : others).add((
        uid: peer,
        id: id,
        name: display.isEmpty ? loc.chHistoryUnknown : display,
        card: card,
      ));
    }
    return favorite..addAll(others);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final history = widget.history;
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.chHistoryNew),
      body: CallsBody(
        child: ListenableBuilder(
          listenable: history,
          builder: (context, _) {
            if (!history.valid)
              return AndroidStateView.empty(title: loc.chHistorySignIn);
            final people = _people(loc);
            final waiting = _searching || _loading && _query.isEmpty;
            final failed = _query.isNotEmpty
                ? _searchFailed
                : _contactsFailed || _inboxFailed;
            return CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppSearchField(
                          hint: loc.chHistoryPeople,
                          compact: true,
                          margin: EdgeInsets.zero,
                          debounce: Duration.zero,
                          onChanged: _search,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        AppButton.subtle(
                          icon: AppIcons.link01,
                          label: loc.chHistoryRooms,
                          onPressed: () => CallRooms.open(context),
                        ),
                      ],
                    ),
                  ),
                ),
                if (failed)
                  SliverToBoxAdapter(
                    child: AndroidStateView.error(
                      compact: true,
                      onAction: () async {
                        if (_query.isNotEmpty) {
                          _search(_query);
                        } else {
                          _watch();
                        }
                      },
                    ),
                  ),
                if (people.isEmpty && waiting)
                  const SliverToBoxAdapter(child: NChatInboxSkeleton(rows: 4))
                else if (people.isEmpty && !failed)
                  SliverToBoxAdapter(
                    child: AndroidStateView.empty(
                      title: _query.isEmpty
                          ? loc.chHistoryFindPeople
                          : loc.ncNoResults,
                      compact: true,
                    ),
                  ),
                SliverList.builder(
                  itemCount: people.length,
                  itemBuilder: (context, index) {
                    final person = people[index];
                    final favorite = history.favorite(person.id);
                    final start =
                        index == 0 ||
                        favorite != history.favorite(people[index - 1].id);
                    return Column(
                      key: ValueKey(person.uid),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (start)
                          CallSection(
                            favorite
                                ? loc.novaInboxFavorites
                                : _query.isEmpty
                                ? loc.ncContactsSection
                                : loc.ncSearchTitle,
                          ),
                        _contact(context, person, loc),
                      ],
                    );
                  },
                ),
                if (people.isNotEmpty && _searching)
                  const SliverToBoxAdapter(child: Center(child: AppLoading())),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _contact(BuildContext context, _Contact person, AppLocalizations loc) {
    final history = widget.history;
    final username = person.card['username'] ?? '';
    final colors = context.appColors;
    return NChatInboxRow(
      avatarSize: 44,
      avatar: CallAvatar(
        name: person.name,
        card: person.card,
        history: history,
      ),
      onTap: () => _actions.profile(context, person.card),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NChatInboxName(
                  uid: history.decorations ? person.uid : null,
                  child: Text(
                    person.name,
                    style: colors.typography.bodyStrong,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (username.isNotEmpty)
                  Text(
                    '@$username',
                    style: colors.typography.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: _actions,
            builder: (context, busy, _) => busy == person.uid
                ? const SizedBox(
                    width: AppSpacing.touchTarget * 2,
                    child: Center(child: AppLoading(size: AppIconSize.md)),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final type in CallType.values)
                        AppIconButton(
                          icon: type == CallType.video
                              ? AppIcons.video01
                              : AppIcons.call,
                          tooltip: type == CallType.video
                              ? loc.ncCallVideo
                              : loc.ncCallVoice,
                          color: colors.accent,
                          onPressed: busy == null
                              ? () => _actions.start(
                                  context,
                                  person.card,
                                  type,
                                  conversationId: _rooms[person.uid] ?? '',
                                )
                              : null,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
