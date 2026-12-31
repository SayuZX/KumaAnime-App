import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/features/nchat/media/camera.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/features/nchat/chat_info/chat_info.dart'
    show NChatInfoPage, AndroidGroupInfoPage;
import 'package:kumaanime/features/nchat/home/controllers/conversation_actions.dart';
import 'package:kumaanime/features/nchat/home/pages/message_requests_page.dart';
import 'package:kumaanime/features/nchat/home/widgets/conversation_list.dart';
import 'package:kumaanime/features/nchat/home/widgets/inbox_surface.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChannelPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatFoldersPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCallLogPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatQuestsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCreateCommunityPage.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatActivity.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';
import 'package:kumaanime/features/chat/controllers/inbox_controller.dart';
import 'package:kumaanime/features/chat/widgets/inbox_actions.dart';
import 'package:kumaanime/features/chat/widgets/inbox_header.dart';
import 'package:kumaanime/features/nchat/communities/discovery_sliver.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/invitations/invite_inbox.dart';
import 'package:kumaanime/features/nchat/widgets/inbox_navigation.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSearchPage.dart';

/// The desktop workspace wraps the same live inbox without mounting a second
/// backend subscription. Its controller survives compact room navigation.
class InboxScreen extends StatefulWidget {
  const InboxScreen({
    super.key,
    required this.uid,
    required this.support,
    this.workspaceBuilder,
    this.onBack,
    this.archiveBuilder,
  }) : assert(support != null),
       assert(archiveBuilder != null || workspaceBuilder != null),
       archiveOnly = false;

  const InboxScreen.archived({super.key, required this.uid})
    : archiveOnly = true,
      support = null,
      workspaceBuilder = null,
      archiveBuilder = null,
      onBack = null;

  final String uid;
  final bool archiveOnly;
  final Widget? support;
  final VoidCallback? onBack;
  final WidgetBuilder? archiveBuilder;
  final Widget Function(InboxController controller, Widget inbox)?
  workspaceBuilder;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> with WidgetsBindingObserver {
  late final _inbox = InboxController(widget.uid, archived: widget.archiveOnly);
  bool _foreground = true;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _inbox.resume(_visible && _foreground);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _inbox.resume(_visible && _foreground);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inbox.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pane = NChatAppearanceScope(
      child: _InboxPane(host: widget, inbox: _inbox),
    );
    final workspace = widget.workspaceBuilder;
    if (workspace != null) return workspace(_inbox, pane);
    return ColoredBox(
      color: context.appColors.background,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: pane,
          ),
        ),
      ),
    );
  }
}

class _InboxPane extends StatefulWidget {
  const _InboxPane({required this.host, required this.inbox});
  final InboxScreen host;
  final InboxController inbox;

  @override
  State<_InboxPane> createState() => _InboxPaneState();
}

class _InboxPaneState extends State<_InboxPane> {
  final _chat = ChatService.instance;
  final _selected = <String>{};
  final _settings = NChatSettings.instance;
  late final _actions = ConversationActions(_inbox);
  Stream<NChatChannel?>? _official;
  bool _busy = false;
  bool? _showFilters;
  InboxController get _inbox => widget.inbox;
  bool get _current => mounted && _inbox.current;
  bool get _selecting => _selected.isNotEmpty;
  bool get _workspace => widget.host.workspaceBuilder != null;

  @override
  void initState() {
    super.initState();
    _inbox.addListener(_update);
    _inbox.feed.addListener(_selectionChanged);
  }

  @override
  void dispose() {
    _inbox.removeListener(_update);
    _inbox.feed.removeListener(_selectionChanged);
    super.dispose();
  }

  void _update() {
    if (!_inbox.visible) _official = null;
    setState(_pruneSelection);
  }

  void _selectionChanged() {
    if (_selecting) _update();
  }

  void _pruneSelection() {
    if (!_selecting || _busy) return;
    _selected.retainAll(
      _inbox.conversations
          .where(
            (c) =>
                _selected.contains(c.id) &&
                _inbox.matches(c, _inbox.unreadOf(c)),
          )
          .map((c) => c.id),
    );
  }

  void _toggleSelection(String id) {
    if (_busy || !_current) return;
    _inbox.searchFocus.unfocus();
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  void _exitSelection() {
    if (!_busy) setState(_selected.clear);
  }

  Future<void> _startChatWith(Map<String, String> user) async {
    final uid = user['uid'] ?? '';
    if (!_current ||
        _busy ||
        uid.isEmpty ||
        uid == _inbox.uid ||
        _chat.blocked.contains(uid))
      return;
    final loc = AppLocalizations.of(context);
    _inbox.searchFocus.unfocus();
    setState(() => _busy = true);
    try {
      final conv = await _chat.openConversationWith(uid);
      if (!_current || !_inbox.visible) return;
      _inbox.started(
        user: user,
        archive: _workspace && _chat.archived.contains(conv.id),
      );
      _openConversation(conv);
    } catch (error) {
      Logs.messages.log('open conversation failed: $error');
      if (_current) {
        if (error is ChatAccessDenied) {
          AppNotification.warning(loc.ncChatNotAllowed);
        } else {
          AppNotification.error(loc.msgStartChatFailed);
        }
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _openInfo(Conversation conv) async {
    if (!_current || !_inbox.allowed(conv)) return;
    var message = false;
    void open() {
      message = true;
      Navigator.of(context).pop();
    }

    final result = await NChatRoutes.push<Object?>(
      context,
      conv.kind == 'direct'
          ? NChatInfoPage(conversation: conv, onMessage: open)
          : AndroidGroupInfoPage(conversation: conv, onMessage: open),
    );
    if (!_current) return;
    if (message || result is String)
      await _openConversation(conv, jump: result is String ? result : null);
  }

  Future<void> _openConversation(Conversation conv, {String? jump}) async {
    if (!_current || ModalRoute.isCurrentOf(context) == false) return;
    _inbox.searchFocus.unfocus();
    if (!conv.participants.contains(_inbox.uid) ||
        conv.kind == 'support' ||
        conv.kind == 'direct' &&
            _chat.blocked.contains(conv.otherParticipant(_inbox.uid)))
      return;
    if (_workspace && jump == null) {
      _inbox.openRoom(conv);
      return;
    }
    await NChatRoutes.push<void>(
      context,
      AndroidChatRoomPage(
        conversationId: conv.id,
        initialMessageId: jump,
        peerInfo: _inbox.peerOf(conv),
        kind: nchatKindFrom(conv.kind),
      ),
    );
    if (_current) setState(_pruneSelection);
  }

  Future<void> _change(Future<void> Function() action) async {
    if (!_current) return;
    try {
      await action();
    } catch (error) {
      Logs.messages.log('inbox update failed: $error');
      if (_current)
        AppNotification.error(AppLocalizations.of(context).ncActionFailed);
    }
    if (_current) _update();
  }

  Future<void> _bulk(
    Future<void> Function(String id) action, {
    bool delete = false,
  }) async {
    if (_busy || !_selecting) return;
    final ids = _selected.toList();
    setState(() => _busy = true);
    try {
      if (delete &&
          !await InboxActions.confirmDelete(context, count: ids.length))
        return;
      await _change(() async {
        for (final id in ids) {
          if (!_current) return;
          await action(id);
          _selected.remove(id);
        }
      });
    } finally {
      if (_current) {
        setState(() {
          _busy = false;
          _pruneSelection();
        });
      }
    }
  }

  Future<void> _bulkArchive() async {
    if (_busy || !_selecting) return;
    final ids = _selected.toList();
    final archive = !_inbox.archived;
    setState(() => _busy = true);
    try {
      await _actions.archive(AppLocalizations.of(context), ids, archive);
    } finally {
      if (_current)
        setState(() {
          _busy = false;
          _pruneSelection();
        });
    }
  }

  Future<void> _delete(String id) async {
    await _chat.deleteConversationForMe(id);
    if (!_current) return;
    await _inbox.setFavorite(id, false);
    if (!_current) return;
    if (_chat.pinned.contains(id)) await _chat.setPinnedConversation(id, false);
    if (!_current) return;
    for (final folderId in _chat.foldersOf(id)) {
      if (!_current) return;
      await _chat.setFolderMembership(folderId, id, false);
    }
    if (!_current) return;
    if (_chat.archived.contains(id)) await _chat.setArchived(id, false);
    if (_current)
      AppNotification.success(AppLocalizations.of(context).ncDeleteChat);
  }

  Future<void> _editFolders(Future<void> Function() edit) => _change(() async {
    await edit();
    if (_current) _inbox.refreshFolders();
  });

  Future<void> _openFolderSheet(Conversation room) async {
    final convId = room.id;
    if (!_current) return;
    final loc = AppLocalizations.of(context);
    await AppBottomSheet.show<void>(
      context,
      title: loc.ncAddToFolder,
      child: StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final folders = _chat.folders;
          final members = {
            for (final folder in folders)
              if (_inbox.rules[folder.id]?.matches(room) == true) folder.id,
          };
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.lg,
                  ),
                  child: Text(
                    loc.ncNoFolders,
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySub,
                  ),
                )
              else
                for (final folder in folders)
                  AppSheetOption(
                    icon: AppIcons.folder01,
                    label: folder.name,
                    selected: members.contains(folder.id),
                    onTap: () async {
                      final next = !members.contains(folder.id);
                      await _editFolders(
                        () =>
                            !next &&
                                _inbox.rules[folder.id]?.automatic(room) == true
                            ? _chat.setFolderExclusion(folder.id, convId, true)
                            : _chat.setFolderMembership(
                                folder.id,
                                convId,
                                next,
                              ),
                      );
                      if (sheetContext.mounted && _current)
                        setSheetState(() {});
                    },
                  ),
              AppSheetOption(
                icon: AppIcons.folderAdd,
                label: loc.ncNewFolder,
                selected: false,
                onTap: () async {
                  final name = await AppDialog.input(
                    sheetContext,
                    title: loc.ncNewFolder,
                    hint: loc.ncFolderName,
                    confirmLabel: loc.ncCreate,
                  );
                  if (name == null || name.trim().isEmpty) return;
                  await _editFolders(() async {
                    await _chat.createFolder(name, conversationIds: [convId]);
                  });
                  if (sheetContext.mounted && _current) setSheetState(() {});
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openCamera() async {
    if (!_current || _busy) return;
    final loc = AppLocalizations.of(context);
    final targets = _inbox.conversations
        .where(
          (c) =>
              _inbox.allowed(c) &&
              !_chat.archived.contains(c.id) &&
              c.canPost(_inbox.uid),
        )
        .toList();
    if (targets.isEmpty) {
      AppNotification.info(loc.ncNoResults);
      return;
    }
    _inbox.searchFocus.unfocus();
    setState(() => _busy = true);
    XFile? shot;
    try {
      if (!await NChatPermissionSheet.camera(context) || !_current) return;
      shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
      );
      if (shot == null || !_current) return;
      final convId = await AppBottomSheet.show<String>(
        context,
        title: loc.ncCamera,
        scrollable: false,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: targets.length,
          itemBuilder: (context, index) {
            final conv = targets[index];
            return AppSheetOption(
              icon: AppIcons.image01,
              label: _inbox.peerOf(conv)['nickname'] ?? conv.name,
              selected: false,
              onTap: () => Navigator.of(context).pop(conv.id),
            );
          },
        ),
      );
      if (convId == null || !_current) return;
      final saved = await RoomDelivery.instance.enqueue(
        convId,
        PendingText(
          sender: _inbox.uid,
          text: '',
          reply: null,
          replyName: '',
          type: MessageType.image,
          localPath: shot.path,
          extras: {'fileName': shot.name},
        ),
      );
      if (!_current) return;
      if (saved) {
        AppNotification.info(loc.nxPending);
      } else {
        AppNotification.error(loc.roomStorageFailed);
      }
    } catch (error) {
      Logs.messages.log('Camera share failed: ${error.runtimeType}');
      if (_current) AppNotification.error(loc.msgSendFailed);
    } finally {
      if (shot != null) await discardCameraShot(shot.path);
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _openCreateSheet() async {
    _inbox.searchFocus.unfocus();
    final picked = await NChatCreateSheet.show(context);
    if (picked == null || !_current) return;
    final kind = switch (picked) {
      NChatCreateChoice.group => CommunityKind.group,
      NChatCreateChoice.channel => CommunityKind.channel,
      NChatCreateChoice.community => CommunityKind.community,
      NChatCreateChoice.newMessage => null,
    };
    if (kind == null) {
      _inbox.newMessage();
      return;
    }
    final created = await NChatRoutes.push<Conversation>(
      context,
      AndroidCreateCommunityPage(initialKind: kind),
    );
    if (created != null && _current) await _openCreated(created);
  }

  Future<void> _discussion() async {
    _inbox.searchFocus.unfocus();
    final joined = await chooseChatDiscussion(context);
    if (_current && joined != null) await _openCreated(joined);
  }

  Future<void> _openCreated(Conversation conversation) {
    _inbox.switchSpace(InboxSpace.of(conversation));
    _inbox.started(
      archive: _workspace && _chat.archived.contains(conversation.id),
    );
    return _openConversation(conversation);
  }

  Future<void> _openPage(Widget page) async {
    if (!_current) return;
    _inbox.searchFocus.unfocus();
    await NChatRoutes.push<void>(context, page);
    if (_current) {
      _inbox.refreshFolders();
      _update();
    }
  }

  void _archive() {
    _inbox.searchFocus.unfocus();
    final build = widget.host.archiveBuilder;
    if (build != null) {
      _openPage(build(context));
    } else {
      _inbox.select(NChatInboxFilter.all, archive: true);
    }
  }

  void _backFromArchive() {
    if (widget.host.archiveOnly) {
      Navigator.of(context).maybePop();
    } else {
      _inbox.select(NChatInboxFilter.all);
    }
  }

  void _searchAll({bool saved = false}) => _openPage(
    AndroidNChatSearchPage(
      saved: saved,
      archived: _inbox.archived,
      initialQuery: saved ? '' : _inbox.search.text,
      initial: _inbox.conversations,
      initialPeers: _inbox.searchPeers,
    ),
  );

  List<NChatMenuEntry> _menu(
    AppLocalizations loc, {
    required bool includeCalls,
    required bool includeCompose,
  }) => [
    if (includeCompose)
      NChatMenuEntry(
        icon: AppIcons.messageAdd01,
        label: loc.ncNewChat,
        onTap: _openCreateSheet,
      ),
    if (includeCalls)
      NChatMenuEntry(
        icon: AppIcons.call,
        label: loc.homeCalls,
        onTap: () => _openPage(const AndroidCallLogPage()),
      ),
    NChatMenuEntry(
      icon: AppIcons.search01,
      label: loc.homeSearchAll,
      onTap: _searchAll,
    ),
    NChatMenuEntry(
      icon: AppIcons.userAdd01,
      label: loc.friendsAdd,
      onTap: () => _openPage(const AndroidFriendsPage(showAdd: true)),
    ),
    NChatMenuEntry(
      icon: AppIcons.shield01,
      label: loc.ncClan,
      onTap: () => _openPage(const AndroidClanPage()),
    ),
    NChatMenuEntry(
      icon: AppIcons.bookmark01,
      label: loc.homeSaved,
      onTap: () => _searchAll(saved: true),
    ),
    NChatMenuEntry(
      icon: AppIcons.mailOpen01,
      label: loc.homeRequests,
      onTap: () => _openPage(MessageRequestsPage(uid: _inbox.uid)),
    ),
    NChatMenuEntry(
      icon: AppIcons.settings01,
      label: loc.ncSettings,
      onTap: () => _openPage(const AndroidNChatSettingsPage()),
    ),
    NChatMenuEntry(
      icon: AppIcons.film01,
      label: loc.ncDiscussion,
      onTap: _discussion,
    ),
    NChatMenuEntry(
      icon: AppIcons.camera01,
      label: loc.ncCamera,
      onTap: _openCamera,
    ),
    NChatMenuEntry(
      icon: AppIcons.folder01,
      label: loc.ncFolders,
      onTap: () => _openPage(const AndroidChatFoldersPage()),
    ),
    NChatMenuEntry(
      icon: AppIcons.award01,
      label: loc.ncQuests,
      onTap: () => _openPage(const AndroidNChatQuestsPage()),
    ),
  ];

  Widget _header(AppLocalizations loc) {
    if (_selecting) {
      final muted = _selected.every(_chat.muted.contains);
      return InboxSelectionHeader(
        count: _selected.length,
        muted: muted,
        onExit: _exitSelection,
        archived: _inbox.archived,
        onArchive: _bulkArchive,
        onRead: () async {
          final selected = {
            for (final room in _inbox.conversations)
              if (_selected.contains(room.id)) room.id: room,
          };
          await _bulk((id) async {
            final room = selected[id];
            if (room != null)
              await _chat.markRead(
                id,
                through: room.lastMessageAt,
                messageId: room.lastMessageId,
              );
          });
        },
        onMute: () => _bulk((id) => _chat.setMuted(id, !muted)),
        onDelete: () => _bulk(_delete, delete: true),
      );
    }
    if (_inbox.archived) {
      return InboxHeader(
        back: _backFromArchive,
        title: loc.ncArchived,
        archived: true,
        actions: [
          AppIconButton(
            icon: AppIcons.search01,
            tooltip: loc.ncSearchChats,
            onPressed: _searchAll,
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        final title = context.appColors.typography.subtitle;
        final titleSize = MediaQuery.textScalerOf(context)
            .scale(title.fontSize!);
        final fixedSlots = widget.host.onBack == null ? 2 : 3;
        final available =
            bounds.maxWidth -
            AppSpacing.xxxl -
            AppSpacing.touchTarget * (fixedSlots + 1) -
            titleSize * 3;
        final showCompose = available >= AppSpacing.touchTarget;
        final showCalls = available >= AppSpacing.touchTarget * 2;
        return InboxHeader(
          title: loc.homeTitle,
          identity: InboxIdentity(
            uid: _inbox.uid,
            onTap: () => _openPage(const AndroidNChatAccountPage()),
          ),
          back: widget.host.onBack,
          actions: [
            widget.host.support!,
            if (showCalls)
              AppIconButton(
                icon: AppIcons.call,
                tooltip: loc.homeCalls,
                onPressed: () => _openPage(const AndroidCallLogPage()),
              ),
            NChatOverflowMenuButton(
              size: AppSpacing.touchTarget,
              entriesBuilder: () {
                _inbox.searchFocus.unfocus();
                return _menu(
                  loc,
                  includeCalls: !showCalls,
                  includeCompose: !showCompose,
                );
              },
            ),
            if (showCompose) InboxComposeButton(onPressed: _openCreateSheet),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!_current || _settings.owner != _inbox.uid) {
      return const AndroidStateView.offline(onAction: null, scrollable: true);
    }
    final filters =
        _inbox.inChats &&
        ((_showFilters ?? _inbox.folders.isNotEmpty) ||
            _inbox.filter != NChatInboxFilter.all ||
            _inbox.folderId != null);
    return AbsorbPointer(
      absorbing: _busy,
      child: InboxSurface(
        cancelSelection: _selecting ? _exitSelection : null,
        onRefresh: _inbox.refresh,
        child: TickerMode(
          enabled: _inbox.visible,
          child: NChatInboxView(
          storageKey: PageStorageKey(
            'inbox:${_inbox.uid}:${widget.host.archiveOnly}',
          ),
          header: _header(loc),
          activeSection: _inbox.archived ? null : _inbox.space,
          navigation: Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: AnimatedBuilder(
                    animation: _inbox.feed,
                    builder: (_, _) => InboxNavigation(
                      active: _inbox.space,
                      hidden: _inbox.hidden,
                      indicators: _inbox.results().indicators,
                      onSelected: _inbox.switchSpace,
                    ),
                  ),
                ),
                if (_inbox.inChats)
                  Semantics(
                    expanded: filters,
                    child: AppIconButton(
                      tooltip: loc.ncFilter,
                      icon: AppIcons.filterHorizontal,
                      tonal: filters,
                      isSelected: filters,
                      onPressed: () {
                        _inbox.searchFocus.unfocus();
                        setState(() => _showFilters = !filters);
                        if (filters) _inbox.select(NChatInboxFilter.all);
                      },
                    ),
                  ),
              ],
            ),
          ),
          hidden: _inbox.hidden,
          counts: () => _inbox.results().counts,
          showArchive: _inbox.inChats && !_inbox.hidden.contains('archive'),
          showFilters: filters,
          searchTrailing: _inbox.query.isNotEmpty && !_inbox.inviteQuery
              ? AppIconButton(
                  icon: AppIcons.search01,
                  tooltip: loc.homeSearchAll,
                  onPressed: _searchAll,
                )
              : InviteInboxButton(
                  uid: _inbox.uid,
                  active: _inbox.visible,
                  onTap: () => _openPage(InviteInbox(uid: _inbox.uid)),
                ),
          scroll: _inbox.scroll,
          controller: _inbox.search,
          focusNode: _inbox.searchFocus,
          onChanged: _inbox.onSearch,
          selected: _inbox.filter,
          unread: _inbox.results().unread,
          archived: _inbox.archived,
          liveCounts: _inbox.feed,
          currentCounts: () {
            final result = _inbox.results();
            return (unread: result.unread, archived: result.archivedUnread);
          },
          folders: _inbox.folders,
          folderId: _inbox.folderId,
          onFolder: (id) => _inbox.select(NChatInboxFilter.all, folder: id),
          onArchive: _archive,
          onCancelSelection: _selecting ? _exitSelection : null,
          onSelected: _inbox.select,
          slivers: [
            if (_busy)
              PinnedHeaderSliver(
                child: LinearProgressIndicator(
                  semanticsLabel: loc.nchatLoading,
                  color: NChatTokens.accent,
                  value:
                      NChatTokens.reduceMotion ||
                          MediaQuery.disableAnimationsOf(context)
                      ? 1
                      : null,
                ),
              ),
            ListenableBuilder(
              listenable: _inbox.feed,
              builder: (context, _) => _content(loc),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).bottom + AppSpacing.lg,
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Widget _content(AppLocalizations loc) {
    final result = _inbox.results();
    final results = result.users;
    final saved =
        _inbox.all &&
        _inbox.query.isEmpty &&
        _settings.list('savedMessages').isNotEmpty;
    final empty = result.rows.isEmpty && results.isEmpty && !saved;
    final searching = _inbox.query.isNotEmpty;
    final newInbox = _inbox.all && !searching;
    final favorites = _inbox.filter == NChatInboxFilter.favorites && !searching;
    final contacts = _inbox.contacts;
    final official = !searching && !_selecting && !_inbox.archived &&
        _inbox.filter == NChatInboxFilter.channels;
    if (!official) _official = null;
    final kind = _inbox.space.discoveryKind;
    final invite = !_inbox.archived && !_selecting && _inbox.inviteQuery;
    final clans = !_inbox.archived && _inbox.space == InboxSpace.clans;
    final discovery =
        !_inbox.archived && !_selecting && !invite && kind != null;
    return SliverMainAxisGroup(
      slivers: [
        if (_inbox.archived && !_selecting && !searching)
          SliverToBoxAdapter(
            child: SwitchListTile.adaptive(
              title: Text(
                loc.homeKeep,
                style: context.appColors.typography.body,
              ),
              value: _settings.flag('keepArchived'),
              onChanged: (enabled) async {
                if (!await _settings.update({'keepArchived': enabled}))
                  AppNotification.error(loc.ncActionFailed);
              },
            ),
          ),
        if (invite)
          SliverToBoxAdapter(
            child: InviteLinkAction(uid: _inbox.uid, value: _inbox.query),
          ),
        if (clans && !_selecting)
          SliverToBoxAdapter(
            child: FluentTile(
              icon: AppIcons.shield01,
              title: result.rows.isEmpty && !searching
                  ? loc.clanBrowse
                  : loc.ncClanInfo,
              trailing: AppIcon(
                Directionality.of(context) == TextDirection.rtl
                    ? NovaIcons.chevronLeft
                    : NovaIcons.chevronRight,
                color: context.appColors.textSub,
                size: AppIconSize.sm,
              ),
              onTap: () => _openPage(const AndroidClanPage()),
            ),
          ),
        if (_inbox.failed) SliverToBoxAdapter(child: _retryRow(_inbox.retry)),
        if (!_inbox.loaded &&
            !_inbox.failed &&
            !_inbox.searching &&
            !_inbox.searchFailed &&
            !invite &&
            empty)
          const SliverToBoxAdapter(child: NChatInboxSkeleton()),
        if (official)
          SliverToBoxAdapter(
            child: StreamBuilder<NChatChannel?>(
              stream: _inbox.visible
                  ? (_official ??= NChatService.instance.watchOfficialChannel())
                  : null,
              builder: (_, snap) {
                final channel = snap.data;
                if (channel == null) {
                  if (result.rows.isNotEmpty || !_inbox.loaded || _inbox.failed)
                    return const SizedBox.shrink();
                  if (snap.hasError) {
                    return _retryRow(() {
                      setState(() {
                        _official = NChatService.instance
                            .watchOfficialChannel();
                      });
                    });
                  }
                  return snap.connectionState == ConnectionState.waiting
                      ? const NChatInboxSkeleton(rows: 1)
                      : AndroidStateView.empty(
                          compact: true,
                          title: loc.ncNoResults,
                        );
                }
                return NChatConversationTile(
                  name: channel.name,
                  avatar: channel.avatar,
                  verified: channel.verified,
                  kind: NChatKind.channel,
                  preview: channel.description.isEmpty
                      ? loc.ncOfficialMessages
                      : channel.description,
                  time: '',
                  onTap: () => _openPage(AndroidChannelPage(channel: channel)),
                );
              },
            ),
          ),
        if (saved && !_selecting)
          SliverToBoxAdapter(
            child: NChatConversationTile(
              name: loc.homeSaved,
              preview: loc.ncTabMessages,
              time: '',
              onTap: () => _searchAll(saved: true),
            ),
          ),
        if (_inbox.loaded && !contacts)
          ConversationList(
            key: ValueKey((
              _inbox.filter,
              _inbox.folderId,
              _inbox.query,
              _inbox.space,
            )),
            rows: result.rows,
            pinned: result.pinned,
            builder: (c) => _snapshot(loc, c),
            onReorder: _selecting
                ? null
                : (pins, from, to) => _actions.reorder(loc, pins, from, to),
          )
        else if (result.rows.isNotEmpty)
          SliverList.builder(
            itemCount: result.rows.length,
            itemBuilder: (_, index) =>
                _snapshot(loc, result.rows[index]).build(),
          ),
        if (_inbox.hasMore)
          SliverToBoxAdapter(
            child: AppButton.subtle(
              label: loc.homeMore,
              onPressed: _inbox.loadMore,
            ),
          ),
        if (!_selecting &&
            (_inbox.searching ||
                _inbox.searchFailed ||
                results.isNotEmpty)) ...[
          SliverToBoxAdapter(
            child: NChatSectionLabel(
              loc.msgSearchUsersSection,
              count: results.isEmpty ? null : results.length,
            ),
          ),
          if (_inbox.searching)
            const SliverToBoxAdapter(child: NChatInboxSkeleton(rows: 2))
          else if (_inbox.searchFailed)
            SliverToBoxAdapter(child: _retryRow(_inbox.scheduleSearch))
          else
            SliverList.builder(
              itemCount: results.length,
              itemBuilder: (_, i) => _contact(results[i]),
            ),
        ],
        if (discovery)
          DiscoverySliver(
            key: ValueKey(kind),
            uid: _inbox.uid,
            kind: kind,
            query: _inbox.query,
            visible: _inbox.visible,
            joined: result.joined,
          ),
        if (empty &&
            (searching || _inbox.filter != NChatInboxFilter.channels) &&
            !invite &&
            !discovery &&
            (!clans || searching) &&
            _inbox.loaded &&
            !_inbox.searching &&
            !_inbox.searchFailed &&
            !_inbox.failed)
          SliverToBoxAdapter(
            child: AndroidStateView(
              compact: true,
              kind: newInbox
                  ? AndroidStateKind.noMessages
                  : AndroidStateKind.empty,
              title: newInbox
                  ? loc.msgEmptyTitle
                  : !searching && _inbox.archived
                  ? loc.ncNoArchived
                  : favorites
                  ? loc.novaInboxNoFavorites
                  : !searching && _inbox.filter == NChatInboxFilter.unread
                  ? loc.msgEmptyUnread
                  : contacts && !searching
                  ? loc.ncNewChat
                  : loc.ncNoResults,
              body: newInbox
                  ? loc.msgEmptyBody
                  : favorites
                  ? loc.novaInboxFavoritesHint
                  : contacts && !searching
                  ? loc.rankingSearchHint
                  : null,
              actionLabel: newInbox ? loc.ncCreateNewMessage : null,
              onAction: newInbox ? _inbox.newMessage : null,
            ),
          ),
      ],
    );
  }

  Widget _retryRow(VoidCallback retry) =>
      AndroidStateView.offline(compact: true, onAction: () async => retry());

  RowSnapshot _snapshot(AppLocalizations loc, Conversation conv) {
    final peer = _inbox.peerOf(conv);
    final id = conv.id;
    return (
      revision: (
        conv,
        loc,
        peer['nickname'],
        peer['username'],
        peer['status'],
        peer['avatar'],
        peer['verified'],
        peer['role'],
        peer['clanTag'],
        peer['decoration'],
        peer['frame'],
        _selected.contains(id),
        _selecting,
        _inbox.room.value?.conversation.id == id,
        _inbox.favorite(id),
        _inbox.senderName(conv),
        _inbox.boardUnread(conv),
        _chat.draftOf(id),
        _inbox.previewOf(id),
        _chat.pinned.contains(id),
        _chat.muted.contains(id),
        _chat.archived.contains(id),
        _inbox.unreadOf(conv),
        _inbox.showUnread,
        _inbox.appearance,
        _settings.flag('autoDraft', room: id),
        conv.lastMessageExpired,
      ),
      build: () => NChatActivity(
        key: ValueKey(id),
        conversation: conv,
        myUid: _inbox.uid,
        presence: _inbox.presence,
        builder: (context, typing, online) => _inbox.contacts
            ? _contact(peer, online: online, conversation: conv)
            : _conversationTile(loc, conv, peer, typing, online),
      ),
    );
  }

  Widget _conversationTile(
    AppLocalizations loc,
    Conversation conv,
    Map<String, String> peer,
    bool typing,
    bool online,
  ) {
    final id = conv.id;
    final direct = conv.kind == 'direct';
    final cleared = conv.clearedFor(_inbox.uid);
    final mine = !cleared && conv.lastSenderId == _inbox.uid;
    final unread = _inbox.unreadOf(conv);
    final pinned = _chat.pinned.contains(id);
    final board = _inbox.boardUnread(conv);
    final display = _inbox.previewOf(id);
    final draft = display && _settings.flag('autoDraft', room: id)
        ? _chat.draftOf(id)
        : '';
    final sender =
        !direct && !mine && display && !cleared && conv.lastSenderId.isNotEmpty
        ? _inbox.senderName(conv)
        : '';
    final message = display && !cleared ? conversationPreview(loc, conv) : '';
    final preview = cleared
        ? ''
        : !display
        ? loc.ncSendMessage
        : sender.isEmpty || message.isEmpty
        ? message
        : '$sender: $message';
    DateTime? recording;
    final now = DateTime.now();
    conv.recording.forEach((uid, at) {
      final end = at.add(const Duration(seconds: 6));
      if (uid != _inbox.uid &&
          conv.canPost(uid) &&
          !at.isAfter(now) &&
          end.isAfter(recording ?? now))
        recording = end;
    });
    final muted = _chat.muted.contains(id);
    final archived = _chat.archived.contains(id);
    final favorite = _inbox.favorite(id);
    return InboxActions(
      id: id,
      unread: unread > 0,
      pinned: pinned,
      muted: muted,
      archived: archived,
      favorite: favorite,
      selecting: _selecting,
      onSelect: () => _toggleSelection(id),
      onFolder: () => _openFolderSheet(conv),
      onProfile: () => _openInfo(conv),
      onNotifications: () => _openPage(NChatNotificationSettings(room: id)),
      onRead: () => _actions.read(loc, conv),
      onPin: () => _actions.pin(loc, id),
      onMute: () => _actions.mute(context, id),
      onArchive: () => _actions.archive(loc, [id], !archived),
      onClear: () => _change(() => _chat.clearHistory(id)),
      onReport: () => _actions.report(context, conv),
      onDelete: () => _change(() => _delete(id)),
      onFavorite: () => _change(() => _inbox.setFavorite(id, !favorite)),
      onBlock:
          direct &&
              conv.otherParticipant(_inbox.uid) != VerifiedClaimService.botUid
          ? () => _change(
              () => _chat.blockUser(conv.otherParticipant(_inbox.uid), true),
            )
          : null,
      builder: (openMenu) => NChatConversationTile(
        name: peer['nickname'] ?? conv.name,
        kind: nchatKindFrom(conv.kind),
        heroTag: _workspace ? null : 'nchat-room:$id',
        highlight: _inbox.query,
        draft: draft,
        mentioned:
            !cleared &&
            _inbox.showUnread &&
            unread > 0 &&
            conv.lastMentions.contains(_inbox.uid),
        recordingUntil: recording,
        preview: board
            ? '${boardUpdateLabel(loc)}${preview.isEmpty ? '' : ' · $preview'}'
            : preview.isEmpty
            ? loc.stateNoMessagesTitle
            : preview,
        time: conversationTimeLabel(loc, conv.lastMessageAt),
        avatar: peer['avatar'] ?? '',
        userId: direct ? conv.otherParticipant(_inbox.uid) : null,
        decorationId: peer['decoration'] ?? '',
        frameId: peer['frame'] ?? '',
        unread: _inbox.showUnread ? unread : 0,
        pinned: pinned,
        muted: muted,
        active: _inbox.room.value?.conversation.id == id,
        verified: peer['verified'] == 'true',
        clanTag: peer['clanTag'] ?? '',
        online: online,
        delivery: mine
            ? nchatReceipt(conv, _inbox.uid, conv.lastMessageAt)
            : null,
        mine: mine,
        selected: _selected.contains(id),
        typing: typing,
        onTap: () {
          if (_selecting) {
            _toggleSelection(id);
          } else {
            _openConversation(conv);
          }
        },
        onLongPressAt: openMenu,
      ),
    );
  }

  Widget _contact(
    Map<String, String> card, {
    bool online = false,
    Conversation? conversation,
  }) {
    final username = card['username'] ?? '';
    return NChatContactTile(
      key: ValueKey(card['uid']),
      highlight: _inbox.query,
      name: card['nickname'] ?? username,
      subtitle: username.isNotEmpty ? '@$username' : card['status'] ?? '',
      avatar: card['avatar'] ?? '',
      userId: card['uid'],
      decorationId: card['decoration'] ?? '',
      frameId: card['frame'] ?? '',
      online: online,
      verified: card['verified'] == 'true',
      clanTag: card['clanTag'] ?? '',
      onTap: () => conversation == null
          ? _startChatWith(card)
          : _openConversation(conversation),
    );
  }
}
