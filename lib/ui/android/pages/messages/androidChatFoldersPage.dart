import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/home/models/folders.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatEmojiPickerSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

class AndroidChatFoldersPage extends StatefulWidget {
  const AndroidChatFoldersPage({super.key});

  @override
  State<AndroidChatFoldersPage> createState() => _AndroidChatFoldersPageState();
}

class _AndroidChatFoldersPageState extends State<AndroidChatFoldersPage> {
  final _chat = ChatService.instance;

  StreamSubscription<List<Conversation>>? _sub;
  final _settings = NChatSettings.instance;
  final _uid = ChatService.instance.uid;
  List<Conversation> _existing = const [];
  Map<String, int> _counts = const {};
  bool _failed = false;
  List<NChatFolder> _folders = const [];
  bool _prefsLoaded = false;
  bool _convLoaded = false;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_syncFolders);
    _bootstrap();
  }

  @override
  void dispose() {
    _settings.removeListener(_syncFolders);
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      await _chat.loadPrefs();
      if (!mounted || _uid != _chat.uid) return;
      _failed = false;
      _prefsLoaded = true;
      _syncFolders();
      _listen();
    } catch (error) {
      Logs.messages.log('Chat folders unavailable: ${error.runtimeType}');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _listen() {
    _chat.cachedConversations().then((cached) {
      if (!mounted || _convLoaded || cached.isEmpty) return;
      _existing = cached;
      _syncFolders();
    });
    _sub = _chat.watchConversations().listen(
      (list) {
        if (!mounted) return;
        if (list.isEmpty && !_chat.available) return;
        _existing = list;
        _convLoaded = true;
        _syncFolders();
      },
      onError: (Object err) {
        Logs.messages.log("folders watchConversations failed: $err");
      },
    );
  }

  void _syncFolders() {
    if (!mounted || !_prefsLoaded || _uid != _chat.uid) return;
    final folders = _chat.folders;
    final types = _settings.list('folderTypes');
    final counts = <String, int>{};
    for (final folder in folders) {
      final rule = FolderRule(folder, types);
      counts[folder.id] = _existing
          .where(
            (c) =>
                c.kind != 'support' &&
                !_chat.archived.contains(c.id) &&
                rule.matches(c),
          )
          .length;
    }
    setState(() {
      _folders = folders;
      _counts = counts;
    });
  }

  Future<void> _reorder(int from, int to) async {
    if (from == to || _uid != _chat.uid) return;
    final next = _folders.map((f) => f.id).toList();
    next.insert(to, next.removeAt(from));
    try {
      await _chat.reorderFolders(next);
    } catch (error) {
      if (mounted) {
        final loc = AppLocalizations.of(context);
        AppNotification.error(novaErrorText(loc, _settings.syncError ?? error, fallback: loc.nchatAccountSaveFailed));
      }
    }
    _syncFolders();
  }

  Future<void> _categories() async {
    final loc = AppLocalizations.of(context);
    final options = {
      for (final tab in InboxSpace.values.skip(1))
        'space:${tab.name}': tab.label(loc),
      for (final filter in NChatInboxFilter.values.skip(1))
        'filter:${filter.name}': filter.label(loc),
      'archive': loc.ncArchived,
      for (final folder in _folders) folder.id: folder.name,
    };
    await AppBottomSheet.show<void>(
      context,
      title: loc.homeCategories,
      child: ListenableBuilder(
        listenable: _settings,
        builder: (_, _) {
          final hidden = _settings.list('hiddenCategories').toSet();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in options.entries)
                SwitchListTile.adaptive(
                  title: Text(entry.value),
                  value: !hidden.contains(entry.key),
                  onChanged: (show) async {
                    if (_chat.uid != _uid) return;
                    final next = _settings.list('hiddenCategories').toSet();
                    show ? next.remove(entry.key) : next.add(entry.key);
                    if (!await _settings.update({
                      'hiddenCategories': next.toList(),
                    })) {
                      final error = _settings.syncError;
                      AppNotification.error(error == null ? loc.nchatAccountSaveFailed : novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed));
                    }
                  },
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _createFolder() async {
    await NChatRoutes.push(context, const _FolderDetailPage(folderId: null));
    _syncFolders();
  }

  Future<void> _importFolderLink() async {
    final loc = AppLocalizations.of(context);
    final link = await AppDialog.input(
      context,
      title: loc.ncImportFolderTitle,
      hint: loc.ncImportFolderLinkHint,
      confirmLabel: loc.ncCreate,
    );
    if (link == null || link.trim().isEmpty || !mounted) return;
    if (_uid != _chat.uid) return;
    Map<String, dynamic>? invite;
    try {
      invite = await _chat.resolveFolderInvite(link);
    } on Exception catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncFolderInviteInvalid));
      return;
    }
    if (!mounted || _uid != _chat.uid) return;
    if (invite == null) {
      AppNotification.warning(loc.ncFolderInviteInvalid);
      return;
    }
    final chats = ((invite['chats'] as List?) ?? [])
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString())))
        .toList();
    final folderName = (invite['folderName'] ?? '').toString();
    try {
      final joined = await _chat.importFolderInvite(link, chats, folderName);
      if (!mounted) return;
      _syncFolders();
      if (_settings.syncing) {
        AppNotification.info(loc.nsOfflinePending);
      } else {
        AppNotification.success(loc.ncFolderImported(joined));
      }
    } on Exception catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncFolderInviteInvalid));
    }
  }

  Future<void> _renameFolder(NChatFolder folder) async {
    final loc = AppLocalizations.of(context);
    final name = await AppDialog.input(
      context,
      title: loc.ncRenameFolder,
      hint: loc.ncFolderName,
      initial: folder.name,
      confirmLabel: loc.ncRename,
    );
    if (name == null || name.trim().isEmpty) return;
    if (!mounted || _uid != _chat.uid) return;
    try {
      await _chat.renameFolder(folder.id, name);
      if (!mounted || _uid != _chat.uid) return;
      if (_settings.syncing) {
        AppNotification.info(loc.nsOfflinePending);
      } else {
        AppNotification.success(loc.ncFolderSaved);
      }
    } on Exception catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, _settings.syncError ?? error, fallback: loc.nchatAccountSaveFailed));
    }
  }

  Future<void> _deleteFolder(NChatFolder folder) async {
    final loc = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      title: loc.ncDeleteFolder,
      body: folder.name,
      confirmLabel: loc.ncDelete,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
    if (!ok) return;
    if (!mounted || _uid != _chat.uid) return;
    final deleted = await _settings.update({
      'folders': [
        for (final f in _chat.folders)
          if (f.id != folder.id) f.toMap(),
      ],
      'folderTypes': _settings
          .list('folderTypes')
          .where((entry) => !entry.startsWith('${folder.id}:'))
          .toList(),
      'hiddenCategories': _settings
          .list('hiddenCategories')
          .where((key) => key != folder.id)
          .toList(),
    });
    if (!mounted || _uid != _chat.uid) return;
    if (!deleted) {
      final error = _settings.syncError;
      AppNotification.error(error == null ? loc.nchatAccountSaveFailed : novaErrorText(loc, error, fallback: loc.nchatAccountSaveFailed));
    } else if (_settings.syncing) {
      AppNotification.info(loc.nsOfflinePending);
    } else {
      AppNotification.success('${folder.name} · ${loc.mlsEntryDeleted}');
    }
  }

  void _openMenu(NChatFolder folder, Offset position) {
    final loc = AppLocalizations.of(context);
    NChatContextMenu.show(
      context,
      position: position,
      header: Row(
        children: [
          AppIcon(
            AppIcons.folder01,
            size: AppIconSize.inline,
            color: NChatTokens.accent,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              folder.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyStrong,
            ),
          ),
        ],
      ),
      entries: [
        NChatMenuEntry(
          icon: AppIcons.edit02,
          label: loc.ncRename,
          onTap: () => _renameFolder(folder),
        ),
        NChatMenuEntry(
          icon: AppIcons.delete02,
          label: loc.ncDelete,
          destructive: true,
          dividerAbove: true,
          onTap: () => _deleteFolder(folder),
        ),
      ],
    );
  }

  void _openFolder(NChatFolder folder) {
    NChatRoutes.push(
      context,
      _FolderDetailPage(folderId: folder.id),
    ).then((_) => _syncFolders());
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final bottom = NovaResponsive.shellBottomClearance(context);

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: CustomScrollView(
        slivers: [
          FluentLargeTitleBar(
            title: loc.ncFolders,
            showBack: true,
            actions: [
              AppIconButton(
                icon: AppIcons.view,
                tooltip: loc.homeCategories,
                onPressed: _categories,
              ),
              AppIconButton(
                icon: AppIcons.link01,
                tooltip: loc.ncImportFolderLink,
                onPressed: _importFolderLink,
              ),
              AppIconButton(
                icon: AppIcons.folderAdd,
                tooltip: loc.ncNewFolder,
                onPressed: _createFolder,
              ),
            ],
          ),
          if (_failed)
            SliverToBoxAdapter(
              child: AndroidStateView.offline(onAction: _bootstrap),
            )
          else if (!_prefsLoaded)
            const SliverToBoxAdapter(child: NChatInboxSkeleton(rows: 4))
          else if (_folders.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: AndroidStateView.empty(
                title: loc.ncNoFolders,
                actionLabel: loc.ncNewFolder,
                onAction: _createFolder,
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              sliver: SliverReorderableList(
                itemCount: _folders.length,
                onReorderItem: _reorder,
                itemBuilder: (context, i) {
                  final folder = _folders[i];
                  return Row(
                    key: ValueKey(folder.id),
                    children: [
                      Semantics(
                        label: loc.homeMove,
                        onIncrease: i > 0 ? () => _reorder(i, i - 1) : null,
                        onDecrease: i + 1 < _folders.length
                            ? () => _reorder(i, i + 1)
                            : null,
                        child: ReorderableDelayedDragStartListener(
                          index: i,
                          child: SizedBox.square(
                            dimension: AppSpacing.touchTarget,
                            child: Center(
                              child: AppIcon(
                                AppIcons.sortByDown01,
                                color: context.appColors.textSub,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: _FolderRow(
                          name: folder.name,
                          count: _counts[folder.id] ?? 0,
                          emoji: folder.emoji,
                          color: folder.color,
                          onTap: () => _openFolder(folder),
                          onMenuAt: (position) => _openMenu(folder, position),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            SliverToBoxAdapter(child: SizedBox(height: bottom)),
          ],
        ],
      ),
    );
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({
    required this.name,
    required this.count,
    required this.onTap,
    required this.onMenuAt,
    this.emoji = '',
    this.color = 'teal',
  });

  final String name;
  final int count;
  final VoidCallback onTap;
  final void Function(Offset position) onMenuAt;
  final String emoji;
  final String color;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final tint = palette.isDark
        ? (nchatAccentThemes[color] ?? nchatAccentThemes['teal']!).dark
        : (nchatAccentThemes[color] ?? nchatAccentThemes['teal']!).light;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (details) => onMenuAt(details.globalPosition),
      child: FluentTileGroup(
        children: [
          FluentTile(
            leading: emoji.isEmpty
                ? AppIcon(AppIcons.folder01, color: tint)
                : Text(emoji, style: const TextStyle(fontSize: 20)),
            title: name,
            onTap: onTap,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  constraints: const BoxConstraints(minWidth: 24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: palette.layerAlt,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: palette.stroke),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$count',
                    style: palette.typography.caption.copyWith(
                      color: palette.textSub,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Builder(
                  builder: (anchorContext) => AppIconButton(
                    icon: AppIcons.moreVertical,
                    tooltip: name,
                    size: 36,
                    iconSize: AppIconSize.inline,
                    color: palette.textSub,
                    onPressed: () => onMenuAt(_anchorOf(anchorContext)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Offset _anchorOf(BuildContext context) {
  final object = context.findRenderObject();
  if (object is! RenderBox || !object.hasSize) return Offset.zero;
  return object.localToGlobal(object.size.bottomLeft(Offset.zero));
}

class _FolderDetailPage extends StatefulWidget {
  const _FolderDetailPage({required this.folderId});

  final String? folderId;

  @override
  State<_FolderDetailPage> createState() => _FolderDetailPageState();
}

class _FolderDetailPageState extends State<_FolderDetailPage> {
  final _chat = ChatService.instance;
  final TextEditingController _name = TextEditingController();
  final _settings = NChatSettings.instance;
  final _owner = ChatService.instance.uid;
  final _types = <String>{};
  String? _created;

  StreamSubscription<List<Conversation>>? _sub;
  List<Conversation> _conversations = const [];
  final Map<String, Map<String, String>> _peers = {};
  final _pendingPeers = <String>{};
  bool _loaded = false;
  bool _offline = false;
  Timer? _timeout;
  bool _saving = false;
  bool _creatingLink = false;

  String _emoji = '';
  String _color = 'teal';
  List<String> _included = [];
  List<String> _excluded = [];

  bool get _isNew => widget.folderId == null;

  @override
  void initState() {
    super.initState();
    final folder = _folder;
    if (folder != null) {
      _name.text = folder.name;
      _emoji = folder.emoji;
      _color = folder.color;
      _included = List.of(folder.conversationIds);
      _excluded = List.of(folder.excludedConversationIds);
      _types.addAll(
        FolderRule.typesOf(folder.id, _settings.list('folderTypes')),
      );
    }
    _listen();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _sub?.cancel();
    _name.dispose();
    super.dispose();
  }

  void _listen() {
    _timeout = Timer(const Duration(seconds: 5), _unavailable);
    _chat.cachedConversations().then((cached) {
      if (!mounted || _loaded || _owner != _chat.uid || cached.isEmpty) return;
      setState(() => _conversations = cached);
      _resolvePeers(cached);
    });
    _sub = _chat.watchConversations().listen(
      (list) {
        if (!mounted || _owner != _chat.uid) return;
        _timeout?.cancel();
        setState(() {
          if (list.isNotEmpty || _chat.available) _conversations = list;
          _loaded = true;
          _offline = list.isEmpty && !_chat.available;
        });
        _resolvePeers(list);
      },
      onError: (Object err) {
        Logs.messages.log('Folder feed failed: ${err.runtimeType}');
        _unavailable();
      },
    );
  }

  void _unavailable() {
    _timeout?.cancel();
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _offline = true;
    });
  }

  Future<void> _retry() async {
    if (_owner == null || _owner != _chat.uid) {
      AppNotification.error(AppLocalizations.of(context).ahSignInAgain);
      return;
    }
    await _sub?.cancel();
    if (!mounted || _owner != _chat.uid) return;
    setState(() {
      _offline = false;
      _loaded = false;
    });
    _listen();
  }

  Future<void> _resolvePeers(List<Conversation> list) async {
    final myUid = _chat.uid;
    if (myUid == null) return;
    final missing = <String>[];
    for (final conv in list) {
      if (conv.kind != 'direct') continue;
      final id = conv.otherParticipant(myUid);
      if (id.isNotEmpty && !_peers.containsKey(id) && _pendingPeers.add(id)) {
        missing.add(id);
      }
    }
    if (missing.isEmpty) return;
    final cards = await _chat.peerCards(missing);
    _pendingPeers.removeAll(missing);
    if (mounted && cards.isNotEmpty) setState(() => _peers.addAll(cards));
  }

  NChatFolder? get _folder {
    if (widget.folderId == null) return null;
    for (final folder in _chat.folders) {
      if (folder.id == widget.folderId) return folder;
    }
    return null;
  }

  Map<String, String> _peerOf(Conversation conv) {
    final peerUid = conv.otherParticipant(_chat.uid ?? '');
    return _peers[peerUid] ??
        {'uid': peerUid, 'nickname': peerUid, 'avatar': ''};
  }

  String _nameOf(Conversation conv) {
    if (conv.kind.isEmpty || conv.kind == 'direct') {
      final alias = _settings.text('nickname', room: conv.id);
      return alias.isEmpty ? _peerOf(conv)['nickname'] ?? '' : alias;
    }
    return conv.name;
  }

  String _avatarOf(Conversation conv) {
    if (conv.kind.isEmpty || conv.kind == 'direct') {
      return _peerOf(conv)['avatar'] ?? '';
    }
    return conv.avatar;
  }

  String _typeLabel(AppLocalizations loc, Conversation conv) {
    if (conv.isClanChat) return loc.ncClan;
    switch (conv.kind) {
      case 'channel':
        return loc.ncKindChannel;
      case 'community':
        return loc.ncKindCommunity;
      case 'group':
        return loc.ncKindGroup;
      default:
        return loc.ncKindDirect;
    }
  }

  List<Conversation> _resolve(List<String> ids) {
    final byId = <String, Conversation>{
      for (final conv in _conversations) conv.id: conv,
    };
    final out = <Conversation>[];
    for (final id in ids) {
      final conv = byId[id];
      if (conv != null) out.add(conv);
    }
    return out;
  }

  Future<void> _pickEmoji() async {
    final picked = await NChatEmojiPickerSheet.show(context);
    if (picked == null || !mounted) return;
    setState(() => _emoji = picked);
  }

  Future<void> _setColor(String id) async {
    if (_color == id) return;
    setState(() => _color = id);
  }

  Future<void> _addChats({required bool excluding}) async {
    final loc = AppLocalizations.of(context);
    final blocked = {..._included, ..._excluded};
    final candidates = _conversations
        .where(
          (c) =>
              c.kind != 'support' &&
              !c.id.startsWith('support_') &&
              !blocked.contains(c.id),
        )
        .toList();
    final picked = await _showChatPicker(loc, candidates);
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() {
      if (excluding) {
        _excluded = [..._excluded, ...picked];
      } else {
        _included = [..._included, ...picked];
      }
    });
  }

  Future<void> _removeChat(String convId, {required bool excluding}) async {
    setState(() {
      if (excluding) {
        _excluded = _excluded.where((id) => id != convId).toList();
      } else {
        _included = _included.where((id) => id != convId).toList();
      }
    });
  }

  Future<List<String>?> _showChatPicker(
    AppLocalizations loc,
    List<Conversation> candidates,
  ) {
    final picked = <String>{};
    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTokens.scrim,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          return Container(
            height: MediaQuery.sizeOf(context).height * 0.72,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            decoration: BoxDecoration(
              color: AppTokens.sheet,
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTokens.textSub.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 4, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          loc.ncAddChatsSheetTitle,
                          style: NChatText.title,
                        ),
                      ),
                      IconButton(
                        onPressed: picked.isEmpty
                            ? null
                            : () =>
                                  Navigator.of(sheetContext)
                                      .pop(picked.toList()),
                        icon: Icon(
                          Icons.check,
                          color: picked.isEmpty
                              ? AppTokens.textSub.withValues(alpha: 0.45)
                              : NChatTokens.accent,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: candidates.isEmpty
                      ? Center(
                          child: Text(
                            loc.ncNoOtherChats,
                            style: AppTypography.caption,
                          ),
                        )
                      : ListView.builder(
                          itemCount: candidates.length,
                          itemBuilder: (context, i) {
                            final conv = candidates[i];
                            final checked = picked.contains(conv.id);
                            return _FolderPickRow(
                              name: _nameOf(conv),
                              preview: _typeLabel(loc, conv),
                              avatar: _avatarOf(conv),
                              userId: conv.kind == 'direct'
                                  ? conv.otherParticipant(_chat.uid ?? '')
                                  : null,
                              online:
                                  conv.kind == 'direct' &&
                                  _peerOf(conv)['online'] == 'true',
                              checked: checked,
                              onTap: () => setSheetState(() {
                                if (checked) {
                                  picked.remove(conv.id);
                                } else {
                                  picked.add(conv.id);
                                }
                              }),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _createInviteLink() async {
    final loc = AppLocalizations.of(context);
    final folderId = widget.folderId;
    if (folderId == null) return;
    setState(() => _creatingLink = true);
    try {
      final link = await _chat.createFolderInviteLink(folderId);
      if (!mounted || _owner != _chat.uid) return;
      if (link == null) {
        AppNotification.warning(loc.ncNoShareableChats);
        return;
      }
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) AppNotification.success(loc.ncInviteLinkCreated);
    } on PlatformException {
      if (mounted) AppNotification.error(loc.novaClipboardFailed);
    } on Exception catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.ncFolderInviteInvalid));
    } finally {
      if (mounted) setState(() => _creatingLink = false);
    }
  }

  Future<void> _save() async {
    final loc = AppLocalizations.of(context);
    final name = _name.text.trim();
    if (name.isEmpty || _saving || _owner != _chat.uid) return;
    setState(() => _saving = true);
    try {
      if (_isNew && _created == null) {
        final folder = await _chat.createFolder(
          name,
          emoji: _emoji,
          color: _color,
          conversationIds: _included,
          excludedConversationIds: _excluded,
        );
        _created = folder?.id;
      }
      if (!mounted || _owner != _chat.uid) return;
      final id = widget.folderId ?? _created;
      final folders = _chat.folders;
      if (id == null || !folders.any((f) => f.id == id))
        throw StateError('folder_missing');
      final types = _settings
          .list('folderTypes')
          .where((s) => !s.startsWith('$id:'));
      final ok = await _settings.update({
        'folders': [
          for (final f in folders)
            (f.id != id
                    ? f
                    : f.copyWith(
                        name: name,
                        emoji: _emoji,
                        color: _color,
                        conversationIds: _included,
                        excludedConversationIds: _excluded,
                      ))
                .toMap(),
        ],
        'folderTypes': [...types, for (final type in _types) '$id:$type'],
      });
      if (!ok) throw StateError('folder_not_saved');
      if (!mounted) return;
      Navigator.of(context).pop();
      if (_settings.syncing) {
        AppNotification.info(loc.nsOfflinePending);
      } else {
        AppNotification.success(loc.ncFolderSaved);
      }
    } catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, _settings.syncError ?? error, fallback: loc.nchatAccountSaveFailed));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final bottom = NovaResponsive.shellBottomClearance(context);

    if (!_isNew && _folder == null) {
      return Scaffold(
        backgroundColor: palette.background,
        body: CustomScrollView(
          slivers: [
            FluentLargeTitleBar(title: loc.ncFolders, showBack: true),
            SliverFillRemaining(
              hasScrollBody: false,
              child: AndroidStateView.empty(title: loc.ncNoFolders),
            ),
          ],
        ),
      );
    }

    if (!_loaded && _conversations.isEmpty) {
      return Scaffold(
        backgroundColor: palette.background,
        body: CustomScrollView(
          slivers: [
            FluentLargeTitleBar(
              title: _isNew ? loc.ncNewFolder : loc.ncFolders,
              showBack: true,
            ),
            const SliverToBoxAdapter(child: NChatInboxSkeleton(rows: 5)),
          ],
        ),
      );
    }

    if (_offline && _conversations.isEmpty) {
      return Scaffold(
        backgroundColor: palette.background,
        body: CustomScrollView(
          slivers: [
            FluentLargeTitleBar(
              title: _isNew ? loc.ncNewFolder : loc.ncFolders,
              showBack: true,
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: AndroidStateView.offline(onAction: _retry),
            ),
          ],
        ),
      );
    }

    final includedConvs = _resolve(_included);
    final excludedConvs = _resolve(_excluded);

    return Scaffold(
      backgroundColor: palette.background,
      appBar: NChatSettingsBar(
        title: _isNew ? loc.ncNewFolder : loc.ncFolders,
        busy: _saving,
        onSave: _name.text.trim().isEmpty ? null : _save,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(12, 12, 12, bottom),
        children: [
          NChatSettingsSection(
            children: [
              NChatSettingsField(
                controller: _name,
                hint: loc.ncFolderName,
                onChanged: (_) => setState(() {}),
                suffix: IconButton(
                  onPressed: _pickEmoji,
                  icon: _emoji.isEmpty
                      ? Icon(
                          Icons.emoji_emotions_outlined,
                          color: palette.textSub,
                        )
                      : Text(_emoji, style: const TextStyle(fontSize: 20)),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          NChatSettingsSection(
            label: loc.homeFoldersAuto,
            children: [
              Padding(
                padding: AppSpacing.cardInsets,
                child: Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final type in FolderRule.types)
                      FilterChip(
                        label: Text(FolderRule.label(type, loc)),
                        selected: _types.contains(type),
                        onSelected: (enabled) => setState(() {
                          enabled ? _types.add(type) : _types.remove(type);
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          NChatSettingsSection(
            label: loc.ncIncludedChats,
            footer: loc.ncIncludedChatsHelp,
            children: [
              NChatSettingsAction(
                icon: AppIcons.addCircle,
                label: loc.ncAddChats,
                onTap: () => _addChats(excluding: false),
              ),
              for (final conv in includedConvs)
                NChatSettingsRow(
                  label: _nameOf(conv),
                  value: _typeLabel(loc, conv),
                  trailing: IconButton(
                    icon: AppIcon(
                      AppIcons.cancel01,
                      size: AppIconSize.inline,
                      color: palette.textSub,
                    ),
                    tooltip: loc.ncRemoveFromFolder,
                    onPressed: () => _removeChat(conv.id, excluding: false),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          NChatSettingsSection(
            label: loc.ncExcludedChats,
            footer: loc.ncExcludedChatsHelp,
            children: [
              NChatSettingsAction(
                icon: AppIcons.minusSign,
                label: loc.ncAddChatsToExclude,
                onTap: () => _addChats(excluding: true),
              ),
              for (final conv in excludedConvs)
                NChatSettingsRow(
                  label: _nameOf(conv),
                  value: _typeLabel(loc, conv),
                  trailing: IconButton(
                    icon: AppIcon(
                      AppIcons.cancel01,
                      size: AppIconSize.inline,
                      color: palette.textSub,
                    ),
                    tooltip: loc.ncRemoveFromFolder,
                    onPressed: () => _removeChat(conv.id, excluding: true),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          NChatSettingsSection(
            label: loc.ncFolderColorLabel,
            footer: loc.ncFolderColorHelp,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: NChatColorSwatchRow(
                  selectedId: _color,
                  onSelected: _setColor,
                  size: 34,
                  options: [
                    for (final id in nchatAccentThemeIds)
                      NChatColorSwatch(
                        id: id,
                        color: palette.isDark
                            ? nchatAccentThemes[id]!.dark
                            : nchatAccentThemes[id]!.light,
                        label: id,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!_isNew) ...[
            const SizedBox(height: 16),
            NChatSettingsSection(
              label: loc.ncShareFolder,
              footer: loc.ncShareFolderHelp,
              children: [
                NChatSettingsAction(
                  icon: AppIcons.link01,
                  label: loc.ncCreateInviteLink,
                  badge: loc.ncShareFolderNewBadge,
                  busy: _creatingLink,
                  onTap: _createInviteLink,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FolderPickRow extends StatelessWidget {
  const _FolderPickRow({
    required this.name,
    required this.preview,
    required this.avatar,
    required this.userId,
    required this.online,
    required this.checked,
    required this.onTap,
  });

  final String name;
  final String preview;
  final String avatar;
  final String? userId;
  final bool online;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: NChatTokens.accent.withValues(alpha: 0.08),
        highlightColor: NChatTokens.accent.withValues(alpha: 0.05),
        child: NovaNameplate(
          uid: userId,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.sm + 2,
            ),
            child: Row(
              children: [
                FluentAvatar(
                  avatar: avatar,
                  name: name,
                  userId: userId,
                  inChat: true,
                  size: 42,
                  online: online,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NovaIdentityName(
                        uid: userId,
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: palette.typography.bodyStrong.copyWith(
                            fontSize: 14.5,
                          ),
                        ),
                      ),
                      if (preview.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: palette.typography.caption,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                _FolderCheck(checked: checked),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderCheck extends StatelessWidget {
  const _FolderCheck({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppAnimations.fast,
      child: checked
          ? AppIcon(
              AppIcons.checkmarkCircle02,
              key: const ValueKey<bool>(true),
              size: 24,
              color: NChatTokens.accent,
            )
          : Container(
              key: const ValueKey<bool>(false),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: context.appColors.strokeStrong,
                  width: 2,
                ),
              ),
            ),
    );
  }
}
