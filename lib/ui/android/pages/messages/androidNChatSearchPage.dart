import 'dart:async';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/home/controllers/search_controller.dart';
import 'package:kumaanime/features/nchat/home/models/search.dart';
import 'package:kumaanime/features/nchat/home/services/saved_messages.dart';
import 'package:kumaanime/features/nchat/home/widgets/highlight.dart';
import 'package:kumaanime/features/nchat/invitations/invite_inbox.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanDetailPage.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';

class AndroidNChatSearchPage extends StatefulWidget {
  const AndroidNChatSearchPage({
    super.key,
    this.initialQuery = '',
    this.initial = const [],
    this.saved = false,
    this.archived = false,
    this.initialPeers = const {},
  });
  final Map<String, Map<String, String>> initialPeers;
  final List<Conversation> initial;
  final String initialQuery;
  final bool saved;
  final bool archived;

  @override
  State<AndroidNChatSearchPage> createState() => _AndroidNChatSearchPageState();
}

class _AndroidNChatSearchPageState extends State<AndroidNChatSearchPage> {
  final _chat = ChatService.instance;
  final _scroll = ScrollController();
  late final _field = TextEditingController(text: widget.initialQuery);
  late final _model = HomeSearchController(
    uid: _chat.uid ?? '',
    initial: widget.initial,
    initialPeers: widget.initialPeers,
    saved: widget.saved,
    archived: widget.archived,
  )..change(widget.initialQuery);
  bool _opening = false;
  String get uid => _model.uid;
  bool get current => mounted && _model.current;
  String get _term => nchatSearchQuery(_model.query);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    NChatSettings.instance.addListener(_settingsChanged);
  }

  void _settingsChanged() {
    if (!mounted) return;
    if (current && widget.saved) _model.refreshSaved();
    setState(() {});
  }

  void _nearEnd() {
    final results = _model.results;
    if (_scroll.position.extentAfter < 280 &&
        results.more &&
        !results.failed &&
        !results.busy)
      _model.load();
  }

  void _reset() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    NChatSettings.instance.removeListener(_settingsChanged);
    _model.dispose();
    _field.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _date() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDate: _model.day ?? DateTime.now(),
    );
    if (!current || date == null) return;
    _reset();
    _model.selectDate(date);
  }

  void _submit(String value) {
    FocusScope.of(context).unfocus();
    _model.change(value);
    unawaited(_model.history());
    if (!_model.results.initialized) _model.load();
  }

  Map<String, String> _peer(Conversation room) {
    if (room.kind != 'direct') return nchatGroupPeer(room);
    final id = room.otherParticipant(uid);
    final card = _model.peers[id] ?? {'uid': id, 'nickname': id};
    final nickname = NChatSettings.instance.text('nickname', room: room.id);
    return nickname.isEmpty ? card : {...card, 'nickname': nickname};
  }

  Future<void> _open(Conversation room, {String? jump}) async {
    if (!current ||
        ModalRoute.isCurrentOf(context) == false ||
        !room.participants.contains(uid) ||
        room.kind == 'direct' &&
            _chat.blocked.contains(room.otherParticipant(uid)))
      return;
    FocusScope.of(context).unfocus();
    unawaited(_model.history());
    await NChatRoutes.push<void>(
      context,
      AndroidChatRoomPage(
        conversationId: room.id,
        peerInfo: _peer(room),
        kind: nchatKindFrom(room.kind),
        initialMessageId: jump,
      ),
    );
    if (!current) return;
    if (widget.saved) _model.refreshSaved();
    await _model.refreshRoom(room.id);
  }

  Future<void> _openContact(Map<String, String> card) async {
    final loc = AppLocalizations.of(context);
    final id = card['uid'] ?? '';
    if (!current ||
        _opening ||
        id.isEmpty ||
        id == uid ||
        _chat.blocked.contains(id))
      return;
    _opening = true;
    try {
      final room = await _chat.openConversationWith(id);
      if (current) await _open(room);
    } catch (error) {
      Logs.messages.log('Open search hit failed: ${error.runtimeType}');
      if (current)
        AppNotification.error(
          error is ChatAccessDenied
              ? loc.ncChatNotAllowed
              : loc.msgStartChatFailed,
        );
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: ListenableBuilder(
              listenable: _model,
              builder: (context, _) {
                if (!current)
                  return const AndroidStateView.offline(
                    onAction: null,
                    scrollable: true,
                  );
                final day = _model.day;
                final short =
                    MediaQuery.sizeOf(context).height -
                        MediaQuery.viewInsetsOf(context).bottom <
                    250;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          const BackButton(),
                          Expanded(
                            child: AppSearchField(
                              controller: _field,
                              compact: true,
                              margin: EdgeInsets.zero,
                              hint: widget.saved
                                  ? loc.homeSaved
                                  : widget.archived
                                  ? loc.ncArchived
                                  : loc.ncSearchTitle,
                              autofocus:
                                  !widget.saved && widget.initialQuery.isEmpty,
                              debounce: Duration.zero,
                              onChanged: (text) {
                                _reset();
                                _model.change(text);
                              },
                              onSubmitted: _submit,
                            ),
                          ),
                          AppIconButton(
                            icon: AppIcons.calendar03,
                            tooltip: loc.homeDate,
                            onPressed: _date,
                            isSelected: day != null,
                          ),
                        ],
                      ),
                    ),
                    if (!short) _tabs(loc),
                    if (day != null && !short)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
                          ),
                          child: InputChip(
                            label: Text(
                              DateFormat.yMMMd(loc.localeName).format(day),
                            ),
                            onDeleted: () => _model.selectDate(null),
                          ),
                        ),
                      ),
                    Expanded(
                      child: CustomScrollView(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          if (short) SliverToBoxAdapter(child: _tabs(loc)),
                          ..._content(loc),
                          const SliverToBoxAdapter(
                            child: SizedBox(height: AppSpacing.xxl),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabs(AppLocalizations loc) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    child: Row(
      spacing: AppSpacing.sm,
      children: [
        for (final tab in HomeSearchTab.values)
          if (tab == HomeSearchTab.all ||
              tab.messagesOnly ||
              !widget.saved &&
                  (!widget.archived || tab != HomeSearchTab.people))
            ChoiceChip(
              showCheckmark: false,
              label: Text(tab.label(loc)),
              selected: tab == _model.tab,
              selectedColor: context.appColors.accentSoft,
              onSelected: (_) {
                _reset();
                _model.select(tab);
              },
            ),
      ],
    ),
  );

  Iterable<Widget> _content(AppLocalizations loc) sync* {
    final data = _model.results;
    if (_model.invite) {
      yield SliverToBoxAdapter(
        child: InviteLinkAction(uid: uid, value: _model.query),
      );
      return;
    }
    if (_model.offline || data.failed) {
      yield SliverToBoxAdapter(
        child: AndroidStateView.offline(compact: true, onAction: _model.retry),
      );
    }
    if (_model.browsing) {
      if (_model.recent.isNotEmpty) {
        yield SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(child: NChatSectionLabel(loc.friendsRecent)),
              AppIconButton(
                icon: AppIcons.eraser,
                tooltip: loc.homeClearSearch,
                onPressed: () => _model.history(clear: true),
              ),
            ],
          ),
        );
        yield SliverList.builder(
          itemCount: _model.recent.length,
          itemBuilder: (_, i) {
            final term = _model.recent[i];
            return FluentTile(
              icon: AppIcons.clock01,
              title: term,
              onTap: () {
                _field.value = TextEditingValue(
                  text: term,
                  selection: TextSelection.collapsed(offset: term.length),
                );
                _reset();
                _submit(term);
              },
            );
          },
        );
      }
      if (!widget.archived && _model.suggestions.isNotEmpty) {
        yield _section(loc.ncContactsSection, _model.suggestions, _contact);
      } else if (_model.recent.isEmpty && !_model.loading) {
        yield SliverToBoxAdapter(
          child: AndroidStateView(
            kind: AndroidStateKind.noResults,
            compact: true,
            title: loc.ncSearchTitle,
            body: loc.ncSearchPrompt,
          ),
        );
      }
    } else {
      if (data.chats.isNotEmpty && _model.tab != HomeSearchTab.people)
        yield _section(loc.ncTabChats, data.chats.values, (c) => _room(c, loc));
      if (data.people.isNotEmpty)
        yield _section(loc.homePeople, data.people.values, _contact);
      if (data.hits.isNotEmpty)
        yield _section(
          widget.saved ? loc.homeSaved : loc.ncTabMessages,
          data.hits.values,
          (h) => _hit(h, loc),
        );
      if (data.directory.isNotEmpty)
        yield _section(
          loc.ncDiscoverSection,
          data.directory.values,
          (room) => NChatContactTile(
            name: room.name,
            avatar: room.avatar,
            verified: room.verified,
            highlight: _term,
            subtitle: room.publicSlug.isEmpty
                ? room.description
                : '@${room.publicSlug}',
            onTap: () {
              unawaited(_model.history());
              openChatInvite(context, room);
            },
          ),
        );
      if (data.clans.isNotEmpty)
        yield _section(
          loc.homeClans,
          data.clans.values,
          (clan) => NChatContactTile(
            name: clan.name,
            avatar: clan.iconUrl,
            highlight: _term,
            subtitle: clan.description,
            clanTag: clan.tag,
            onTap: () {
              unawaited(_model.history());
              AndroidClanDetailPage.open(context, clan.id);
            },
          ),
        );
      if (!data.busy && !data.failed && data.more) {
        yield SliverToBoxAdapter(
          child: AppButton.subtle(label: loc.homeMore, onPressed: _model.load),
        );
      } else if (data.empty &&
          data.initialized &&
          !data.busy &&
          !data.failed &&
          !_model.offline) {
        yield SliverToBoxAdapter(
          child: AndroidStateView(
            kind: AndroidStateKind.noResults,
            compact: true,
            title: widget.saved && _term.isEmpty
                ? loc.homeNoSaved
                : loc.ncNoResults,
          ),
        );
      }
    }
    if (_model.loading || data.busy || !data.initialized && !_model.browsing)
      yield const SliverToBoxAdapter(child: NChatInboxSkeleton(rows: 2));
  }

  Widget _section<T>(String label, Iterable<T> rows, Widget Function(T) item) {
    final list = rows is List<T> ? rows : rows.toList(growable: false);
    return SliverMainAxisGroup(
      key: ValueKey(label),
      slivers: [
        SliverToBoxAdapter(child: NChatSectionLabel(label, count: list.length)),
        SliverList.builder(
          itemCount: list.length,
          itemBuilder: (context, i) {
            final child = item(list[i]);
            if (i > 5 ||
                MediaQuery.disableAnimationsOf(context) ||
                NChatTokens.reduceMotion)
              return child;
            return AppEntrance(index: i, child: child);
          },
        ),
      ],
    );
  }

  Widget _contact(Map<String, String> card) {
    final username = card['username'] ?? '';
    return NChatContactTile(
      name: card['nickname'] ?? username,
      userId: card['uid'],
      avatar: card['avatar'] ?? '',
      subtitle: username.isNotEmpty ? '@$username' : (card['status'] ?? ''),
      highlight: _term,
      decorationId: card['decoration'] ?? '',
      frameId: card['frame'] ?? '',
      verified: card['verified'] == 'true',
      online: card['online'] == 'true',
      clanTag: card['clanTag'] ?? '',
      onTap: () => _openContact(card),
    );
  }

  Widget _room(Conversation c, AppLocalizations loc) {
    final peer = _peer(c);
    final account = NChatAccountService.instance;
    final preview =
        !c.lastMessageExpired &&
        account.isLoadedFor(uid) &&
        account.prefs.messagePreview &&
        NChatSettings.instance.flag('chatPreview', room: c.id) &&
        !NChatSettings.instance.flag('hidePreview', room: c.id);
    final mine = !c.clearedFor(uid) && c.lastSenderId == uid;
    return NChatConversationTile(
      name: peer['nickname'] ?? c.name,
      avatar: peer['avatar'] ?? '',
      userId: c.kind == 'direct' ? peer['uid'] : null,
      highlight: _term,
      kind: nchatKindFrom(c.kind),
      heroTag: 'nchat-room:${c.id}',
      preview: c.clearedFor(uid)
          ? loc.stateNoMessagesTitle
          : preview
          ? conversationPreview(loc, c)
          : loc.ncMessage,
      time: conversationTimeLabel(loc, c.lastMessageAt),
      verified: peer['verified'] == 'true',
      decorationId: peer['decoration'] ?? '',
      frameId: peer['frame'] ?? '',
      clanTag: peer['clanTag'] ?? '',
      online: peer['online'] == 'true',
      mine: mine,
      delivery: mine ? nchatReceipt(c, uid, c.lastMessageAt) : null,
      unread: NChatSettings.instance.flag('showUnread')
          ? c.unread[uid] ?? 0
          : 0,
      muted: _chat.muted.contains(c.id),
      pinned: _chat.pinned.contains(c.id),
      onTap: () => _open(c),
    );
  }

  Widget _hit(HomeHit hit, AppLocalizations loc) {
    final peer = _peer(hit.room);
    final message = hit.message;
    final name = peer['nickname'] ?? hit.room.name;
    if (message.isExpired) return const SizedBox.shrink();
    final file = message.extras['fileName'];
    final caption = message.text.isNotEmpty
        ? message.text
        : file is String && file.isNotEmpty
        ? file
        : messagePreview(loc, message);
    final userId = hit.room.kind == 'direct' ? peer['uid'] : null;
    return NChatInboxRow(
      avatarSize: AppSpacing.touchTarget,
      avatar: FluentAvatar(
        avatar: peer['avatar'] ?? '',
        name: name,
        userId: userId,
        size: AppSpacing.touchTarget,
        inChat: true,
      ),
      onTap: () => _open(hit.room, jump: message.id),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NChatInboxName(
                  uid: userId,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.appColors.typography.bodyStrong,
                  ),
                ),
                Text(
                  conversationTimeLabel(loc, message.createdAt),
                  style: context.appColors.typography.caption,
                ),
                HomeHighlight(
                  nchatStripFormatting(caption),
                  term: _model.query,
                  lines: 2,
                  style: context.appColors.typography.bodySub,
                ),
              ],
            ),
          ),
          if (widget.saved)
            AppIconButton(
              icon: AppIcons.bookmarkCheck01,
              tooltip: loc.homeUnsaveMessage,
              onPressed: () =>
                  SavedMessages.toggle(context, hit.room.id, message.id),
            ),
        ],
      ),
    );
  }
}
