import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:intl/intl.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSearchPage.dart';
import 'package:kumaanime/features/nchat/invitations/space_link.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatViewers.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';

int _asInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  if (raw is String) return int.tryParse(raw.trim()) ?? 0;
  return 0;
}

String _asString(dynamic raw) => raw == null ? '' : raw.toString().trim();

Map<dynamic, dynamic> _asMap(dynamic raw) =>
    raw is Map ? raw : const <dynamic, dynamic>{};

int _channelSubscribers(NChatChannel channel) => channel.subscribers > 0
    ? channel.subscribers
    : _asInt(
        channel.data['subscribers'] ??
            channel.data['subscriberCount'] ??
            channel.data['members'],
      );

String _compactCount(AppLocalizations loc, int value) =>
    NumberFormat.compact(locale: loc.localeName).format(value);

class _ChannelPostData {
  const _ChannelPostData({
    this.views = 0,
    this.videoUrl = '',
    this.videoThumb = '',
    this.videoDuration = 0,
    this.videoSize = 0,
    this.actionUrl = '',
  });

  final int views;
  final String videoUrl;
  final String videoThumb;
  final int videoDuration;
  final int videoSize;
  final String actionUrl;

  bool get hasVideo => videoUrl.isNotEmpty || videoThumb.isNotEmpty;

  bool get hasAction => actionUrl.isNotEmpty;

  bool get hasViews => views > 0;

  bool get isPlain => !hasVideo && !hasAction && !hasViews;

  factory _ChannelPostData.from(NChatPost post) {
    final map = post.extras.isNotEmpty
        ? post.extras
        : post.data.isNotEmpty
        ? post.data
        : post.raw;
    if (map.isEmpty) return const _ChannelPostData();
    final video = _asMap(map['video'] ?? map['attachment'] ?? map['media']);
    final action = _asMap(map['action'] ?? map['button']);
    return _ChannelPostData(
      views: _asInt(map['views'] ?? map['viewCount']),
      videoUrl: _asString(
        video['url'] ?? video['videoUrl'] ?? map['videoUrl'] ?? map['video'],
      ),
      videoThumb: _asString(
        video['thumb'] ??
            video['thumbnail'] ??
            video['preview'] ??
            map['videoThumb'] ??
            map['thumbnail'],
      ),
      videoDuration: _asInt(video['duration'] ?? map['duration']),
      videoSize: _asInt(
        video['size'] ?? video['fileSize'] ?? map['fileSize'] ?? map['size'],
      ),
      actionUrl: _asString(
        map['instantViewUrl'] ??
            map['instantView'] ??
            action['url'] ??
            action['instantViewUrl'],
      ),
    );
  }
}

class AndroidChannelPage extends StatefulWidget {
  final NChatChannel channel;

  const AndroidChannelPage({super.key, required this.channel});

  @override
  State<AndroidChannelPage> createState() => _AndroidChannelPageState();
}

class _AndroidChannelPageState extends State<AndroidChannelPage> {
  late final _owner = _chat.uid;
  bool get _current => mounted && _owner != null && _owner == _chat.uid;
  String get _joinedKey => 'nchat_channel_joined:$_owner';

  final TextEditingController _composeCtrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final GlobalKey _menuKey = GlobalKey();
  final ChatService _chat = ChatService.instance;

  StreamSubscription<List<NChatPost>>? _sub;
  List<NChatPost> _posts = const [];
  final Map<String, String> _authorNames = {};

  bool _canPost = false;
  bool _posting = false;
  bool _loading = true;
  bool _failed = false;
  bool _joined = false;
  bool _joining = false;
  bool get _muted => NChatSettings.instance.isMuted(_channelKey);
  bool _showFab = false;
  int _unread = 0;
  int _subscribers = 0;
  String _seenNewest = '';

  @override
  void initState() {
    super.initState();
    _subscribers = _channelSubscribers(widget.channel);
    NChatSettings.instance.addListener(_settingsChanged);
    _scroll.addListener(_onScroll);
    _checkRole();
    _loadLocalState();
    _subscribe();
  }

  @override
  void dispose() {
    _sub?.cancel();
    NChatSettings.instance.removeListener(_settingsChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _composeCtrl.dispose();
    super.dispose();
  }

  void _settingsChanged() {
    if (!_current) {
      _sub?.cancel();
      _composeCtrl.clear();
      _posts = const [];
      _canPost = false;
    }
    if (mounted) setState(() {});
  }

  String get _channelKey => 'nchat_channel_${widget.channel.id}';

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> _checkRole() async {
    final role = await RoleGate.instance.fetchRole();
    if (!_current) return;
    setState(() => _canPost = NChatService.announcerRoles.contains(role));
  }

  Future<void> _loadLocalState() async {
    var joined = false;
    try {
      final box = await _box();
      final raw = (box.get(_joinedKey) as List?) ?? const [];
      joined = raw.map((e) => e.toString()).contains(widget.channel.id);
    } catch (err) {
      Logs.messages.log('[NCHAT] channel join state failed: $err');
    }
    try {
      await _chat.loadPrefs();
    } catch (err) {
      Logs.messages.log('[NCHAT] channel prefs failed: $err');
    }
    if (_current && !_joining) setState(() => _joined = joined);
  }

  void _subscribe() {
    _sub?.cancel();
    _sub = NChatService.instance.watchOfficialPosts().listen(
      _onData,
      onError: (Object err) {
        Logs.messages.log('[NCHAT] channel posts failed: $err');
        if (!mounted) return;
        setState(() {
          _loading = false;
          _failed = true;
        });
      },
    );
  }

  void _onData(List<NChatPost> posts) {
    final newest = posts.isEmpty ? '' : posts.first.id;
    final atBottom = !_scroll.hasClients || _scroll.offset <= 24;
    var unread = _unread;
    if (_seenNewest.isNotEmpty && newest != _seenNewest) {
      final index = posts.indexWhere((p) => p.id == _seenNewest);
      unread = index < 0 ? posts.length : index;
    }
    if (!mounted) return;
    setState(() {
      _posts = posts;
      _loading = false;
      _failed = false;
      if (_seenNewest.isEmpty || atBottom) {
        _seenNewest = newest;
        _unread = 0;
      } else {
        _unread = unread;
      }
    });
    unawaited(_resolveAuthors(posts));
  }

  Future<void> _resolveAuthors(List<NChatPost> posts) async {
    final missing = posts
        .map((p) => (p.data['authorId'] ?? '').toString())
        .where((id) => id.isNotEmpty && !_authorNames.containsKey(id))
        .toSet();
    if (missing.isEmpty) return;
    final authors = await _chat.memberInfos(missing.toList(growable: false));
    if (!mounted || authors.isEmpty) return;
    setState(() {
      for (final author in authors) {
        _authorNames[author['uid']!] = author['nickname'] ?? '';
      }
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final offset = _scroll.offset;
    final show = offset > 220;
    final newest = _posts.isEmpty ? '' : _posts.first.id;
    final clear = offset <= 24 && (_unread > 0 || _seenNewest != newest);
    if (show == _showFab && !clear) return;
    setState(() {
      _showFab = show;
      if (clear) {
        _seenNewest = newest;
        _unread = 0;
      }
    });
  }

  Future<void> _retry() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    _subscribe();
  }

  void _jumpToNewest() {
    if (!_scroll.hasClients) return;
    if (NChatTokens.reduceMotion || MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: NChatTokens.normal,
        curve: AppAnimations.curve,
      );
    }
    setState(() {
      _unread = 0;
      _seenNewest = _posts.isEmpty ? '' : _posts.first.id;
    });
  }

  Future<void> _post(String text) async {
    final loc = AppLocalizations.of(context);
    final value = text.trim();
    if (value.isEmpty || !_current || _posting || !_canPost) return;
    setState(() => _posting = true);
    final ok = await NChatService.instance.postAnnouncement(value);
    if (!_current) return;
    setState(() => _posting = false);
    if (ok) {
      if (_composeCtrl.text.trim() == value) _composeCtrl.clear();
      FocusScope.of(context).unfocus();
    } else {
      AppNotification.error(loc.nchatPostFailed);
    }
  }

  Future<void> _toggleJoin() async {
    if (!_current || _joining) return;
    final loc = AppLocalizations.of(context);
    final next = !_joined;
    setState(() => _joining = true);
    try {
      final box = await _box();
      if (!_current) return;
      final raw = (box.get(_joinedKey) as List?) ?? const [];
      final ids = raw.whereType<String>().toSet();
      next ? ids.add(widget.channel.id) : ids.remove(widget.channel.id);
      await box.put(_joinedKey, ids.toList());
      if (!_current) return;
      setState(() => _joined = next);
      AppNotification.success(
        next ? loc.ncChannelFollowing : loc.ncChannelUnfollowed,
      );
    } catch (err) {
      Logs.messages.log('[NCHAT] channel follow: ${err.runtimeType}');
      if (_current) AppNotification.error(novaErrorText(loc, err, fallback: loc.ncActionFailed));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _openSearch() {
    NChatRoutes.push(context, const AndroidNChatSearchPage());
  }

  Future<void> _copyChannel() async {
    final loc = AppLocalizations.of(context);
    final description = widget.channel.description.trim();
    final value = description.isEmpty
        ? widget.channel.name
        : '${widget.channel.name}\n$description';
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    AppNotification.success(loc.msgCopied);
  }

  Future<void> _openLink(String url) async {
    final loc = AppLocalizations.of(context);
    final uri = Uri.tryParse(url.trim());
    if (uri == null || url.trim().isEmpty) return;
    try {
      if (SpaceLink.parse(url) != null) {
        final room = await _chat.resolveInvite(url);
        if (!mounted) return;
        if (room == null) {
          AppNotification.warning(loc.ncInviteInvalid);
          return;
        }
        await openChatInvite(context, room);
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        AppNotification.error(loc.cbLinkError);
      }
    } catch (err) {
      Logs.messages.log('[NCHAT] channel link failed: ${err.runtimeType}');
      if (!mounted) return;
      AppNotification.error(novaErrorText(loc, err, fallback: loc.cbLinkError));
    }
  }

  Future<void> _sharePost(NChatPost post) async {
    final data = _ChannelPostData.from(post);
    final buffer = StringBuffer(post.text.trim());
    if (data.videoUrl.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write('\n');
      buffer.write(data.videoUrl);
    }
    if (data.actionUrl.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write('\n');
      buffer.write(data.actionUrl);
    }
    final text = buffer.toString().trim();
    if (text.isEmpty) return;
    await SharePlus.instance.share(ShareParams(text: text));
  }

  Future<void> _showPostActions(NChatPost post, Offset position) async {
    final loc = AppLocalizations.of(context);
    final data = _ChannelPostData.from(post);
    await NChatContextMenu.show(
      context,
      position: position,
      entries: [
        if (_canPost)
          NChatMenuEntry(
            icon: AppIcons.arrowTurnBackward,
            label: loc.ncReply,
            onTap: () => _quotePost(post),
          ),
        NChatMenuEntry(
          icon: AppIcons.share01,
          label: loc.ncForward,
          onTap: () => _sharePost(post),
        ),
        if (post.text.trim().isNotEmpty)
          NChatMenuEntry(
            icon: AppIcons.copy01,
            label: loc.ncCopy,
            onTap: () => _copyText(post.text),
          ),
        if (data.videoUrl.isNotEmpty)
          NChatMenuEntry(
            icon: AppIcons.link01,
            label: loc.ncCopyLinkAction,
            onTap: () => _copyText(data.videoUrl),
          ),
        if (_canPost)
          NChatMenuEntry(
            icon: AppIcons.delete02,
            label: loc.ncDeleteMessage,
            destructive: true,
            dividerAbove: true,
            onTap: () => _confirmDeletePost(post),
          ),
      ],
    );
  }

  void _quotePost(NChatPost post) {
    final quoted = post.text.trim();
    if (quoted.isEmpty) return;
    final existing = _composeCtrl.text;
    final prefix = quoted.split('\n').map((line) => '> $line').join('\n');
    _composeCtrl.text = existing.isEmpty ? '$prefix\n' : '$existing\n$prefix\n';
    _composeCtrl.selection = TextSelection.collapsed(
      offset: _composeCtrl.text.length,
    );
  }

  Future<void> _confirmDeletePost(NChatPost post) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      title: loc.ncDeleteMessage,
      body: loc.msgDeleteConfirm,
      confirmLabel: loc.ncDelete,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
    if (!confirmed || !mounted) return;
    final ok = await NChatService.instance.deleteAnnouncement(post.id);
    if (!mounted || ok) return;
    AppNotification.warning(loc.ncChatNotAllowed);
  }

  Future<void> _copyText(String value) async {
    final loc = AppLocalizations.of(context);
    if (value.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value.trim()));
    if (!mounted) return;
    AppNotification.success(loc.msgCopied);
  }

  Future<void> _openInfo() async {
    final loc = AppLocalizations.of(context);
    final description = widget.channel.description.trim();
    await AppBottomSheet.show<void>(
      context,
      title: widget.channel.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (widget.channel.verified) ...[
                const NChatVerifiedBadge(size: 16),
                const SizedBox(width: AppSpacing.sm),
              ],
              Flexible(
                child: Text(
                  _subscribers > 0
                      ? loc.ncSubscribers(_compactCount(loc, _subscribers))
                      : loc.ncChannelPost,
                  style: AppTypography.caption,
                ),
              ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(description, style: AppTypography.bodySub),
          ],
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }

  Future<void> _openMenu() async {
    final loc = AppLocalizations.of(context);
    final position = NChatContextMenu.anchorBelow(context, _menuKey);
    await NChatContextMenu.show(
      context,
      position: position,
      entries: [
        NChatMenuEntry(
          icon: AppIcons.search01,
          label: loc.ncChatSearch,
          onTap: _openSearch,
        ),
        NChatMenuEntry(
          icon: AppIcons.informationCircle,
          label: loc.ncInfo,
          onTap: () => _openInfo(),
        ),
        NChatMenuEntry(
          icon: _muted ? AppIcons.notification03 : AppIcons.notificationOff01,
          label: _muted ? loc.ncUnmute : loc.ncMute,
          onTap: () => showNChatMute(context, _channelKey),
        ),
        NChatMenuEntry(
          icon: AppIcons.copy01,
          label: loc.ncCopy,
          dividerAbove: true,
          onTap: () => _copyChannel(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!_current)
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(loc.msgStartChatFailed)),
      );
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            _header(loc),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NChatTokens.maxComposerWidth,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _content(loc),
                    PositionedDirectional(
                      end: AppSpacing.lg,
                      bottom: AppSpacing.md,
                      child: _fab(),
                    ),
                  ],
                ),
              ),
            ),
            if (_canPost) _composeBar(loc) else _joinBar(loc),
          ],
        ),
      ),
    );
  }

  Widget _header(AppLocalizations loc) {
    final subtitle = _subscribers > 0
        ? loc.ncSubscribers(_compactCount(loc, _subscribers))
        : widget.channel.description;
    return NChatFloatingHeader(
      title: widget.channel.name,
      subtitle: subtitle,
      avatar: widget.channel.avatar,
      verified: widget.channel.verified,
      onTapTitle: _openInfo,
      actions: [
        AppIconButton(
          key: _menuKey,
          icon: AppIcons.moreHorizontal,
          color: context.appColors.accent,
          tooltip: MaterialLocalizations.of(context).showMenuTooltip,
          size: kMinInteractiveDimension,
          iconSize: AppIconSize.md,
          onPressed: _openMenu,
        ),
      ],
    );
  }

  Widget _fab() {
    final visible = _showFab || _unread > 0;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        duration: NChatTokens.fast,
        opacity: visible ? 1 : 0,
        child: NChatScrollToBottomFab(onTap: _jumpToNewest, badge: _unread),
      ),
    );
  }

  Widget _content(AppLocalizations loc) {
    if (!NChatService.instance.available) {
      return AndroidStateView.offline(
        onAction: _retry,
        compact: true,
        scrollable: true,
      );
    }
    if (_failed) {
      return AndroidStateView.error(
        onAction: _retry,
        compact: true,
        scrollable: true,
      );
    }
    if (_loading && _posts.isEmpty) return _skeleton();
    if (_posts.isEmpty) {
      return AndroidStateView.empty(
        title: loc.nchatChannelEmpty,
        compact: true,
        scrollable: true,
      );
    }
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _posts.length,
      itemBuilder: (context, index) => _postRow(loc, _posts[index]),
    );
  }

  Widget _skeleton() {
    return KumaShimmer(
      enabled:
          !NChatTokens.reduceMotion && !MediaQuery.disableAnimationsOf(context),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        physics: const NeverScrollableScrollPhysics(),
        children: const [
          ShimmerBox(height: 96, radius: NChatTokens.bubbleRadius),
          SizedBox(height: AppSpacing.md),
          ShimmerBox(height: 148, radius: NChatTokens.bubbleRadius),
          SizedBox(height: AppSpacing.md),
          ShimmerBox(height: 72, radius: NChatTokens.bubbleRadius),
          SizedBox(height: AppSpacing.md),
          ShimmerBox(height: 118, radius: NChatTokens.bubbleRadius),
        ],
      ),
    );
  }

  Widget _postRow(AppLocalizations loc, NChatPost post) {
    final data = _ChannelPostData.from(post);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.deferToChild,
              onLongPressStart: (details) =>
                  _showPostActions(post, details.globalPosition),
              child: _postBubble(loc, post, data),
            ),
          ),
          _shareButton(loc, post),
        ],
      ),
    );
  }

  Widget _postBubble(
    AppLocalizations loc,
    NChatPost post,
    _ChannelPostData data,
  ) {
    final authorId = (post.data['authorId'] ?? '').toString();
    final authorName = _authorNames[authorId] ?? '';
    final message = ChatMessage(
      id: post.id,
      senderId: authorName.isEmpty ? '' : authorId,
      type: data.hasVideo ? MessageType.video : MessageType.text,
      text: post.text,
      mediaUrl: data.hasVideo ? data.videoUrl : '',
      createdAt: post.createdAt,
      extras: {if (data.videoDuration > 0) 'duration': data.videoDuration},
    );

    return NChatBubble(
      message: message,
      mine: false,
      delivery: NChatDelivery.sent,
      senderName: authorName.isEmpty ? widget.channel.name : authorName,
      roomSender: authorName.isEmpty ? null : const RoomSender({}, '', '', null),
      showSender: true,
      onTapImage: data.videoUrl.isEmpty
          ? null
          : () => NChatVideoViewer.open(context, data.videoUrl),
      onLinkTap: _openLink,
      trailing: _postExtras(loc, data),
    );
  }

  Widget? _postExtras(AppLocalizations loc, _ChannelPostData data) {
    if (!data.hasAction && !data.hasViews) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (data.hasAction) _instantViewButton(loc, data),
        if (data.hasViews)
          Padding(
            padding: EdgeInsets.only(top: data.hasAction ? 8 : 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  AppIcons.eye,
                  size: AppIconSize.xs,
                  color: AppTokens.textSub,
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    loc.ncViews(_compactCount(loc, data.views)),
                    style: AppTypography.caption,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _instantViewButton(AppLocalizations loc, _ChannelPostData data) {
    return AppButton.secondary(
      expand: true,
      label: loc.ncInstantView,
      icon: AppIcons.flash,
      onPressed: () => _openLink(data.actionUrl),
    );
  }

  Widget _shareButton(AppLocalizations loc, NChatPost post) {
    return AppIconButton(
      icon: AppIcons.share01,
      size: kMinInteractiveDimension,
      tooltip: loc.ncForward,
      tonal: true,
      onPressed: () => _sharePost(post),
    );
  }

  Widget _joinBar(AppLocalizations loc) {
    return Material(
      color: NChatTokens.floatSolid,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NChatTokens.maxComposerWidth,
            ),
            child: Row(
              children: [
                AppIconButton(
                  icon: AppIcons.search01,
                  tooltip: loc.ncSearchTitle,
                  size: kMinInteractiveDimension,
                  tonal: true,
                  onPressed: _openSearch,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: AppSwap(
                    child: AppButton(
                      key: ValueKey(_joined),
                      label: _joined
                          ? loc.ncChannelFollowing
                          : loc.ncChannelFollow,
                      icon: _joined
                          ? AppIcons.checkmarkCircle02
                          : AppIcons.add01,
                      variant: _joined
                          ? AppButtonVariant.secondary
                          : AppButtonVariant.primary,
                      expand: true,
                      onPressed: _joining ? null : _toggleJoin,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _composeBar(AppLocalizations loc) {
    return NChatMessageComposer(
      controller: _composeCtrl,
      hint: loc.nchatAnnouncementHint,
      enabled: !_posting,
      clearOnSend: false,
      onSend: _post,
    );
  }
}
