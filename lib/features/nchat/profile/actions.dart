import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/features/nchat/calls/pages/call_actions.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/account/friendActions.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';

import 'repository.dart';

Uri novaProfileLink(String uid) => Uri.https('n.chat', '/profile/$uid');

String? profileUidFromLink(Uri uri) {
  if (uri.scheme != 'https' ||
      uri.host != 'n.chat' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.length != 2 ||
      uri.pathSegments.first != 'profile')
    return null;
  final uid = uri.pathSegments.last;
  return RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(uid) ? uid : null;
}

Future<void> openNovaProfileLink(BuildContext context, Uri uri) async {
  final uid = profileUidFromLink(uri);
  if (uid == null || SocialService.instance.memberUid == null) {
    final loc = AppLocalizations.of(context);
    AppNotification.warning(
      uid == null ? loc.spLinkUnavailable : loc.friendsSignIn,
    );
    return;
  }
  await NChatRoutes.push<void>(
    context,
    AndroidUserProfilePage(peerUid: uid, peerInfo: const {}),
  );
}

Future<void> shareNovaProfile(String uid, {BuildContext? context}) async {
  final box = context?.findRenderObject();
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: novaProfileLink(uid).toString(),
        sharePositionOrigin: box is RenderBox
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      ),
    );
  } on Exception {
    if (context != null && context.mounted)
      AppNotification.error(AppLocalizations.of(context).ncActionFailed);
  }
}

Future<void> copyProfileValue(BuildContext context, String value) async {
  final loc = AppLocalizations.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) AppNotification.success(loc.accountCopied);
  } on PlatformException {
    if (context.mounted) AppNotification.error(loc.ncActionFailed);
  }
}

class ProfileActions extends StatefulWidget {
  const ProfileActions({
    super.key,
    required this.repo,
    required this.profile,
    required this.access,
    required this.status,
    required this.retry,
    this.onMessage,
    this.avatarTag,
  });
  final ProfileRepository repo;
  final UserProfile profile;
  final ProfileData access;
  final String status;
  final VoidCallback retry;
  final VoidCallback? onMessage;
  final Object? avatarTag;
  @override
  State<ProfileActions> createState() => _ProfileActionsState();
}

class _ProfileActionsState extends State<ProfileActions> {
  final _chat = ChatService.instance;
  final _settings = NChatSettings.instance;
  CallActions? _calls;
  late final _changes = Listenable.merge([
    _settings.changes('favorites'),
    _settings.changes('nickname'),
  ]);

  @override
  void dispose() {
    _calls?.dispose();
    super.dispose();
  }

  bool _busy = false;
  String get _uid => widget.repo.uid;
  String get _room => _chat.conversationIdWith(_uid);
  bool get _current =>
      mounted && widget.repo.current && widget.repo.viewer == _chat.uid;

  Future<void> _run(Future<void> Function() work) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on Exception catch (error) {
      if (_current) AppNotification.error(profileFailure(context, error));
    } on StateError {
      if (_current)
        AppNotification.error(AppLocalizations.of(context).ncActionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start([CallType? type]) async {
    if (type == null && widget.onMessage != null) {
      widget.onMessage!();
      return;
    }
    final alias = _settings.text('nickname', room: _room);
    final card = {
      'uid': _uid,
      'nickname': alias.isEmpty ? widget.profile.resolvedName : alias,
      'username': widget.profile.username,
      'avatar': widget.profile.avatar,
    };
    if (type == null) {
      final conversation = await _chat.openConversationWith(_uid);
      if (!_current) return;
      await NChatRoutes.push<void>(
        context,
        AndroidChatRoomPage(conversationId: conversation.id, peerInfo: card),
      );
      return;
    }
    await (_calls ??= CallActions(
      widget.repo.viewer!,
    )).start(context, card, type);
  }

  Future<void> _report() async {
    final loc = AppLocalizations.of(context);
    final reason = await AppDialog.input(
      context,
      title: loc.msgReportUser,
      hint: loc.msgReportReasonHint,
      confirmLabel: loc.msgReport,
      maxLines: 3,
    );
    if (!_current || reason == null || reason.isEmpty) return;
    await _chat.reportMessage(_room, 'user_$_uid', reason);
    if (_current) AppNotification.success(loc.msgReportSent);
  }

  Future<void> _nickname({bool clear = false}) async {
    final loc = AppLocalizations.of(context);
    final name = clear
        ? ''
        : await AppDialog.input(
            context,
            title: loc.spNickname,
            initial: _settings.text('nickname', room: _room),
            confirmLabel: loc.ncSave,
          );
    if (!_current || name == null) return;
    if (name.runes.length > 32) {
      AppNotification.warning(loc.spNicknameLimit);
      return;
    }
    if (!await _settings.update({
          'nickname': name.isEmpty ? null : name,
        }, room: _room) &&
        _current) {
      AppNotification.error(loc.ncActionFailed);
    }
  }

  Future<void> _favorite() async {
    final ids = _settings.list('favorites').toSet();
    if (!ids.remove(_room)) ids.add(_room);
    if (!await _settings.update({'favorites': ids.toList()}) && _current) {
      AppNotification.error(AppLocalizations.of(context).ncActionFailed);
    }
  }

  Future<void> _friend(FriendAction action) =>
      _run(() => performFriendAction(context, _uid, action));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      if (!_current) return const SizedBox.shrink();
      final loc = AppLocalizations.of(context);
      final own = widget.repo.self, status = widget.status;
      final blocked = status == 'blocked';
      final enabled =
          !own && !blocked && status != 'unavailable' && status != 'error';
      final callable =
          enabled &&
          callablePeer(widget.repo.viewer!, _uid) &&
          CallService.instance.available;
      final favorites = enabled && _settings.list('favorites').contains(_room);
      final alias = enabled ? _settings.text('nickname', room: _room) : '';
      final ignored = _chat.ignored.contains(_uid);
      final actions = <(Object, String, VoidCallback)>[
        if (own)
          (
            AppIcons.userEdit01,
            loc.accountEditProfile,
            () => NChatRoutes.push<bool>(
              context,
              EditProfilePage(avatarTag: widget.avatarTag),
            ),
          ),
        if (own)
          (
            AppIcons.settings02,
            loc.ncSettings,
            () => NChatRoutes.push<void>(
              context,
              const AndroidNChatSettingsPage(),
            ),
          ),
        if (enabled && widget.access['messagePrivacy'] == true)
          (AppIcons.message01, loc.msgSendMessage, () => _run(_start)),
        if (callable && widget.access['callPrivacy'] == true)
          (
            AppIcons.call,
            loc.ncCallVoice,
            () => _run(() => _start(CallType.voice)),
          ),
        if (callable && widget.access['videoCallPrivacy'] == true)
          (
            AppIcons.video01,
            loc.ncCallVideo,
            () => _run(() => _start(CallType.video)),
          ),
        if (enabled && status.isEmpty && widget.access['friendPrivacy'] == true)
          (
            AppIcons.userAdd01,
            loc.ncAddFriend,
            () => _friend(FriendAction.send),
          ),
        if (status == 'incoming') ...[
          (
            AppIcons.userCheck01,
            loc.friendsAccept,
            () => _friend(FriendAction.accept),
          ),
          (
            AppIcons.cancel01,
            loc.friendsDecline,
            () => _friend(FriendAction.decline),
          ),
        ],
        if (status == 'outgoing')
          (
            AppIcons.cancel01,
            loc.friendsCancel,
            () => _friend(FriendAction.cancel),
          ),
        if (blocked)
          (
            AppIcons.userBlock01,
            loc.msgUnblock,
            () => _friend(FriendAction.unblock),
          ),
        if (status == 'error') (AppIcons.refresh, loc.retry, widget.retry),
      ];
      final menu = <(Object, String, VoidCallback)>[
        if (own || enabled) ...[
          (
            AppIcons.share01,
            loc.spShareContact,
            () => shareNovaProfile(_uid, context: context),
          ),
          (
            AppIcons.link02,
            loc.spLink,
            () => copyProfileValue(context, novaProfileLink(_uid).toString()),
          ),
        ],
        if (widget.profile.username.isNotEmpty)
          (
            AppIcons.at,
            loc.ncCopyUsername,
            () => copyProfileValue(context, widget.profile.username),
          ),
        (
          AppIcons.copy01,
          loc.ncCopyUserId,
          () => copyProfileValue(context, _uid),
        ),
        if (enabled) ...[
          (AppIcons.userEdit01, loc.spNickname, () => _run(_nickname)),
          if (alias.isNotEmpty)
            (
              AppIcons.eraser,
              loc.spClearNickname,
              () => _run(() => _nickname(clear: true)),
            ),
          (
            AppIcons.star,
            favorites ? loc.novaInboxUnfavorite : loc.novaInboxFavorite,
            () => _run(_favorite),
          ),
          (
            AppIcons.notificationOff01,
            ignored ? loc.ncUnignore : loc.ncIgnore,
            () => _run(() => _chat.setIgnored(_uid, !ignored)),
          ),
          if (status == 'accepted')
            (
              AppIcons.userRemove01,
              loc.friendsRemove,
              () => _friend(FriendAction.remove),
            ),
        ],
        if (!own && !blocked)
          (
            AppIcons.userBlock01,
            loc.msgBlock,
            () => _friend(FriendAction.block),
          ),
        if (!own) (AppIcons.flag02, loc.msgReportUser, () => _run(_report)),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (alias.isNotEmpty)
            Text(alias, style: context.appColors.typography.bodyStrong),
          if (status == 'accepted')
            Text(loc.friendsTab, style: context.appColors.typography.bodySub),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (icon, label, tap) in actions)
                TextButton.icon(
                  onPressed: _busy ? null : tap,
                  icon: AppIcon(icon, size: AppIconSize.sm),
                  label: Text(label),
                ),
              PopupMenuButton<int>(
                enabled: !_busy,
                icon: const AppIcon(AppIcons.moreHorizontal),
                onSelected: (index) => menu[index].$3(),
                itemBuilder: (_) => [
                  for (final (i, action) in menu.indexed)
                    PopupMenuItem(
                      value: i,
                      child: Row(
                        children: [
                          AppIcon(action.$1, size: AppIconSize.sm),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(child: Text(action.$2)),
                        ],
                      ),
                    ),
                ],
              ),
              if (_busy) const AppLoading(),
            ],
          ),
        ],
      );
    },
  );
}
