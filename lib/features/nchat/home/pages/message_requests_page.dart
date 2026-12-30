import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';

/// Keep server-confirmed candidates until refresh: optimistic membership can
/// roll back after a rejected offline write, even while the sheet is closed.
List<Conversation> pendingRequests(
  List<Conversation> candidates,
  NChatSettings settings,
  Set<String> blocked,
) {
  final owner = settings.owner;
  if (owner == null || candidates.isEmpty) return const [];
  final excluded = {
    ...settings.list('acceptedRequests'),
    ...settings.list('archived'),
  };
  return [
    for (final room in candidates)
      if (room.participants.contains(owner) &&
          !excluded.contains(room.id) &&
          !blocked.contains(room.otherParticipant(owner)))
        room,
  ];
}

class MessageRequestsPage extends StatefulWidget {
  const MessageRequestsPage({super.key, required this.uid});
  final String uid;
  @override
  State<MessageRequestsPage> createState() => _MessageRequestsPageState();
}

class _MessageRequestsPageState extends State<MessageRequestsPage> {
  final _chat = ChatService.instance;
  final _settings = NChatSettings.instance;
  final _peers = <String, Map<String, String>>{};
  final _requests = <Conversation>[];
  final _reviewing = <String>{};
  bool _loading = false;
  bool _wasActive = false;
  Object? _error;
  int _generation = 0;
  bool get _active =>
      mounted && widget.uid == _chat.uid && _settings.owner == widget.uid;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_changed);
    _wasActive = _active;
    if (_wasActive) _refresh();
  }

  void _changed() {
    if (!mounted) return;
    final active = _active;
    final restored = active && !_wasActive;
    _wasActive = active;
    if (restored) {
      _refresh();
      return;
    }
    setState(() {
      if (!active) {
        ++_generation;
        _requests.clear();
        _peers.clear();
      }
    });
  }

  @override
  void dispose() {
    _settings.removeListener(_changed);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!_active) {
      if (mounted) AppNotification.error(AppLocalizations.of(context).ahSignInAgain);
      return;
    }
    final generation = ++_generation;
    bool valid() => _active && generation == _generation;
    setState(() {
      _error = null;
      _loading = true;
    });
    final pending = <Conversation>[];
    final peers = <String, Map<String, String>>{};
    try {
      final conversations = await _chat.fetchConversations();
      if (!valid()) return;
      final accepted = _settings.list('acceptedRequests').toSet();
      final pendingEdits = _settings.syncing;
      final rooms = conversations
          .where(
            (c) =>
                c.kind == 'direct' &&
                c.lastSenderId.isNotEmpty &&
                c.lastSenderId != widget.uid &&
                (pendingEdits ||
                    (!_chat.archived.contains(c.id) && !accepted.contains(c.id))),
          )
          .toList();
      for (var i = 0; i < rooms.length && valid(); i += 32) {
        final batch = rooms.sublist(i, (i + 32).clamp(0, rooms.length));
        final response = await novaMemberCall(
          'nchatSearch',
          const Duration(seconds: 20),
          {
            'owner': widget.uid,
            'action': 'requests',
            'rooms': batch.map((c) => c.id).toList(),
          },
        );
        if (!valid()) return;
        final result = response['rooms'];
        if (result is! List || result.any((id) => id is! String)) {
          throw const FormatException('invalid_response');
        }
        final ids = result.toSet();
        final matches = batch.where((c) => ids.contains(c.id));
        final cards = await _chat.peerCards(
          matches.map((c) => c.otherParticipant(widget.uid)),
        );
        if (!valid()) return;
        peers.addAll(cards);
        pending.addAll(matches);
      }
      if (!valid()) return;
      _peers
        ..clear()
        ..addAll(peers);
      _requests
        ..clear()
        ..addAll(pending);
    } on Exception catch (error) {
      if (!valid()) return;
      _error = error;
      final denied = switch (error) {
        NovaMemberException(code: 'unauthenticated' || 'permission-denied') ||
        FirebaseException(
          code: 'unauthenticated' || 'permission-denied',
        ) => true,
        _ => false,
      };
      if (denied) {
        _peers.clear();
        _requests.clear();
      }
    } finally {
      if (valid()) setState(() => _loading = false);
    }
  }

  Future<void> _review(Conversation c, Map<String, String> peer) async {
    if (!_active || !_reviewing.add(c.id)) return;
    try {
      await _choose(c, peer);
    } finally {
      _reviewing.remove(c.id);
    }
  }

  Future<void> _choose(Conversation c, Map<String, String> peer) async {
    final loc = AppLocalizations.of(context);
    final action = await AppBottomSheet.show<String>(
      context,
      title: peer['nickname'] ?? c.lastSenderId,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in [
              ('accept', AppIcons.tick02, loc.homeAccept),
              ('archive', AppIcons.archive, loc.ncArchive),
              ('block', AppIcons.userBlock01, loc.msgBlock),
            ])
              AppSheetOption(
                label: entry.$3,
                icon: entry.$2,
                selected: false,
                onTap: () => Navigator.pop(sheet, entry.$1),
              ),
          ],
        ),
      ),
    );
    if (action == null || !_active || !_requests.contains(c) ||
        _settings.list('acceptedRequests').contains(c.id) ||
        _chat.archived.contains(c.id) ||
        _chat.blocked.contains(c.otherParticipant(widget.uid))) return;
    try {
      if (action == 'block') {
        if (!await AppDialog.confirm(
              context,
              title: loc.friendsBlockTitle,
              body: loc.homeBlockPrompt,
              confirmLabel: loc.msgBlock,
              cancelLabel: loc.ncCancel,
              danger: true,
            ) ||
            !_active)
          return;
        await _chat.blockUser(c.otherParticipant(widget.uid), true);
        if (_active) {
          setState(() => _requests.removeWhere((room) => room.id == c.id));
          AppNotification.success(loc.friendsBlockedDone);
        }
      } else if (action == 'archive') {
        await _chat.setArchived(c.id, true);
        if (!_active) return;
        if (_settings.syncing) {
          AppNotification.info(loc.nsOfflinePending);
        } else {
          AppNotification.success(loc.homeArchiveDone);
        }
      } else {
        if (!await _settings.update({
          'acceptedRequests': {
            ..._settings.list('acceptedRequests'),
            c.id,
          }.toList(),
        })) {
          if (_active) {
            final error = _settings.syncError;
            AppNotification.error(
              error == null
                  ? loc.nchatAccountSaveFailed
                  : novaErrorText(
                      loc,
                      error,
                      fallback: loc.nchatAccountSaveFailed,
                    ),
            );
            await _refresh();
          }
          return;
        }
        if (!_active) return;
        if (_settings.syncing) AppNotification.info(loc.nsOfflinePending);
        await NChatRoutes.push<void>(
          context,
          AndroidChatRoomPage(conversationId: c.id, peerInfo: peer),
        );
      }
    } on Exception catch (error) {
      if (_active) {
        AppNotification.error(
          novaErrorText(loc, error, fallback: loc.ncActionFailed),
        );
        await _refresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final visible = pendingRequests(_requests, _settings, _chat.blocked);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(title: loc.homeRequests),
      body: !_active
          ? AndroidStateView.offline(onAction: _refresh, scrollable: true)
          : SafeArea(
              top: false,
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final room = visible[i];
                        final id = room.otherParticipant(widget.uid);
                        final peer = _peers[id] ?? {'uid': id, 'nickname': id};
                        return NChatConversationTile(
                          key: ValueKey(room.id),
                          name: peer['nickname'] ?? id,
                          avatar: peer['avatar'] ?? '',
                          userId: id,
                          verified: peer['verified'] == 'true',
                          preview: loc.homeRequestHint,
                          time: conversationTimeLabel(loc, room.lastMessageAt),
                          unread: _settings.flag('showUnread')
                              ? room.unread[widget.uid] ?? 0
                              : 0,
                          onTap: () => _review(room, peer),
                        );
                      },
                    ),
                    if (_loading && visible.isEmpty)
                      const SliverToBoxAdapter(
                        child: NChatInboxSkeleton(rows: 3),
                      )
                    else if (_error case final failure?)
                      SliverToBoxAdapter(
                        child: NovaErrorState(
                          error: failure,
                          onRetry: _refresh,
                          compact: visible.isNotEmpty,
                        ),
                      )
                    else if (visible.isEmpty)
                      SliverToBoxAdapter(
                        child: AndroidStateView.empty(
                          title: loc.homeNoRequests,
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
