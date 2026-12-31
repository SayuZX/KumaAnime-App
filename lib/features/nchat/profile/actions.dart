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
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/moderation/repository.dart';
import 'package:kumaanime/features/nchat/moderation/tools.dart';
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
      AppNotification.error(AppLocalizations.of(context).ncShareFailed);
  }
}

Future<void> copyProfileValue(BuildContext context, String value) async {
  final loc = AppLocalizations.of(context);
  try {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) AppNotification.success(loc.accountCopied);
  } on PlatformException {
    if (context.mounted) AppNotification.error(loc.novaClipboardFailed);
  }
}

bool _contactable(String status) =>
    const {'', 'accepted', 'outgoing', 'incoming'}.contains(status);

enum ProfileCommand {
  edit,
  settings,
  share,
  message,
  add,
  accept,
  decline,
  cancel,
  unblock,
  voice,
  video,
  more,
}

class ProfileActionBar extends StatelessWidget {
  const ProfileActionBar({
    super.key,
    required this.status,
    required this.onAction,
    this.access = const {},
    this.callable = false,
    this.busy = false,
  });

  final String status;
  final ValueChanged<ProfileCommand> onAction;
  final ProfileData access;
  final bool callable, busy;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final owner = status == 'self';
    final available = _contactable(status);
    final actions = <(ProfileCommand, Object, String)>[
      if (owner) ...[
        (ProfileCommand.edit, AppIcons.userEdit01, loc.accountEditProfile),
        (ProfileCommand.settings, AppIcons.settings02, loc.ncSettings),
        (ProfileCommand.share, AppIcons.share01, loc.nciShare),
      ],
      if (status == 'blocked')
        (ProfileCommand.unblock, AppIcons.userBlock01, loc.msgUnblock),
      if (available) ...[
        if (status == 'incoming') ...[
          (ProfileCommand.accept, AppIcons.userCheck01, loc.friendsAccept),
          (ProfileCommand.decline, AppIcons.cancel01, loc.friendsDecline),
        ],
        if (access['messagePrivacy'] == true)
          (ProfileCommand.message, AppIcons.message01, loc.msgSendMessage),
        if (status.isEmpty && access['friendPrivacy'] == true)
          (ProfileCommand.add, AppIcons.userAdd01, loc.ncAddFriend),
        if (status == 'outgoing')
          (ProfileCommand.cancel, AppIcons.cancel01, loc.friendsCancel),
        if (callable && access['callPrivacy'] == true)
          (ProfileCommand.voice, AppIcons.call, loc.ncCallVoice)
        else if (callable && access['videoCallPrivacy'] == true)
          (ProfileCommand.video, AppIcons.video01, loc.ncCallVideo),
      ],
      if (!owner) (ProfileCommand.more, AppIcons.moreHorizontal, loc.navMore),
    ];
    final (command, icon, label) = actions.first;
    final longLabel =
        command == ProfileCommand.cancel ||
        command == ProfileCommand.voice ||
        command == ProfileCommand.video;
    final primary = AppButton(
      variant:
          command == ProfileCommand.more || command == ProfileCommand.cancel
          ? AppButtonVariant.secondary
          : AppButtonVariant.primary,
      label: label,
      icon: icon,
      expand: true,
      loading: busy,
      onPressed: busy ? null : () => onAction(command),
    );
    if (actions.length == 1) return primary;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final remaining =
            constraints.maxWidth -
            (actions.length - 1) * (AppSpacing.touchTarget + AppSpacing.sm);
        final split = remaining < scaler.scale(longLabel ? 156 : 120);
        final showLabel =
            !owner &&
            !split &&
            actions[1].$1 != ProfileCommand.more &&
            remaining + AppSpacing.touchTarget >= scaler.scale(320);
        final secondary = <Widget>[
          for (final (index, (command, icon, label)) in actions.skip(1).indexed)
            if (index == 0 && showLabel)
              Expanded(
                child: AppButton.secondary(
                  icon: icon,
                  label: label,
                  expand: true,
                  onPressed: busy ? null : () => onAction(command),
                ),
              )
            else
              AppIconButton(
                icon: icon,
                tooltip: label,
                backgroundColor: context.appColors.layer,
                onPressed: busy ? null : () => onAction(command),
              ),
        ];
        if (split) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              primary,
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                children: secondary,
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: primary),
            for (final action in secondary) ...[
              const SizedBox(width: AppSpacing.sm),
              action,
            ],
          ],
        );
      },
    );
  }
}

class ProfileActions extends StatefulWidget {
  const ProfileActions({
    super.key,
    required this.repo,
    required this.profile,
    required this.access,
    required this.status,
    this.onMessage,
    this.avatarTag,
  });
  final ProfileRepository repo;
  final UserProfile profile;
  final ProfileData access;
  final String status;
  final VoidCallback? onMessage;
  final Object? avatarTag;
  @override
  State<ProfileActions> createState() => _ProfileActionsState();
}

class _ProfileActionsState extends State<ProfileActions> {
  final _chat = ChatService.instance;
  final _settings = NChatSettings.instance;
  CallActions? _calls;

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

  Future<void> _run(Future<void> Function() work, {String? failure}) async {
    if (!_current || _busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on Exception catch (error) {
      if (_current)
        AppNotification.error(failure == null
            ? profileFailure(context, error)
            : novaErrorText(AppLocalizations.of(context), error, fallback: failure));
    } on StateError {
      if (_current)
        AppNotification.error(
          failure ?? AppLocalizations.of(context).ncActionFailed,
        );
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
    if (!_current || reason == null) return;
    if (reason.trim().isEmpty || reason.runes.length > 500) {
      AppNotification.warning(reason.trim().isEmpty ? loc.msgReportReasonHint : loc.epTextTooLong);
      return;
    }
    await _chat.reportMessage(_room, 'user_$_uid', reason.trim());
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
      AppNotification.error(_settings.syncError == null
          ? loc.ncActionFailed
          : novaErrorText(loc, _settings.syncError!, fallback: loc.ncActionFailed));
    }
  }

  Future<void> _favorite() async {
    final ids = _settings.list('favorites').toSet();
    if (!ids.remove(_room)) ids.add(_room);
    if (!await _settings.update({'favorites': ids.toList()}) && _current) {
      final loc = AppLocalizations.of(context);
      AppNotification.error(_settings.syncError == null
          ? loc.ncActionFailed
          : novaErrorText(loc, _settings.syncError!, fallback: loc.ncActionFailed));
    }
  }

  Future<void> _friend(FriendAction action) =>
      _run(() => performFriendAction(context, _uid, action));

  void _command(ProfileCommand action) {
    if (!_current || _busy) return;
    switch (action) {
      case ProfileCommand.edit:
        NChatRoutes.push<bool>(
          context,
          EditProfilePage(avatarTag: widget.avatarTag),
        );
      case ProfileCommand.settings:
        NChatRoutes.push<void>(context, const AndroidNChatSettingsPage());
      case ProfileCommand.share:
        shareNovaProfile(_uid, context: context);
      case ProfileCommand.message:
        _run(_start, failure: AppLocalizations.of(context).msgStartChatFailed);
      case ProfileCommand.voice:
        _run(() => _start(CallType.voice));
      case ProfileCommand.video:
        _run(() => _start(CallType.video));
      case ProfileCommand.add:
        _friend(FriendAction.send);
      case ProfileCommand.accept:
        _friend(FriendAction.accept);
      case ProfileCommand.decline:
        _friend(FriendAction.decline);
      case ProfileCommand.cancel:
        _friend(FriendAction.cancel);
      case ProfileCommand.unblock:
        _friend(FriendAction.unblock);
      case ProfileCommand.more:
        _more();
    }
  }

  String get _relationship {
    if (widget.repo.self) return 'self';
    return widget.status == 'self' ? 'unavailable' : widget.status;
  }

  bool get _enabled => _contactable(widget.status);
  bool get _callable =>
      _enabled &&
      callablePeer(widget.repo.viewer!, _uid) &&
      CallService.instance.available;

  Future<void> _more() async {
    final loc = AppLocalizations.of(context);
    final status = widget.status;
    final enabled = _enabled;
    final blocked = status == 'blocked';
    final favorites = enabled && _settings.list('favorites').contains(_room);
    final alias = enabled ? _settings.text('nickname', room: _room) : '';
    final ignored = _chat.ignored.contains(_uid);
    final viewer = widget.repo.viewer;
    bool permitted() => _current && !widget.repo.self &&
        viewer == SocialService.instance.memberUid &&
        canModerateNova(SocialService.instance.profile);
    final menu = <(Object, String, VoidCallback)>[
      if (_callable &&
          widget.access['videoCallPrivacy'] == true &&
          widget.access['callPrivacy'] == true)
        (
          AppIcons.video01,
          loc.ncCallVideo,
          () {
            if (_callable && widget.access['videoCallPrivacy'] == true)
              _command(ProfileCommand.video);
          },
        ),
      if (enabled) ...[
        (
          AppIcons.share01,
          loc.nciShare,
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
      if (!blocked)
        (AppIcons.userBlock01, loc.msgBlock, () => _friend(FriendAction.block)),
      if (viewer != null && permitted())
        (
          AppIcons.shield01,
          loc.modLabel('tools'),
          () {
            if (permitted()) {
              showModerationTools(
                context,
                ModerationRepository.member(viewer),
                targetUid: _uid,
                permitted: permitted,
              );
            }
          },
        ),
      (AppIcons.flag02, loc.msgReportUser, () => _run(_report)),
    ];
    final selected = await AppBottomSheet.show<int>(
      context,
      title: loc.navMore,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, action) in menu.indexed)
              FluentTile(
                icon: action.$1,
                title: action.$2,
                onTap: () => Navigator.pop(sheet, index),
              ),
          ],
        ),
      ),
    );
    if (_current && status == widget.status && selected != null) {
      menu[selected].$3();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _settings.changes('nickname'),
    builder: (context, _) {
      if (!_current) return const SizedBox.shrink();
      final loc = AppLocalizations.of(context);
      final alias = _enabled ? _settings.text('nickname', room: _room) : '';
      final details = [
        if (alias.isNotEmpty) alias,
        if (widget.status == 'accepted') loc.friendsTab,
        if (widget.status == 'outgoing') loc.friendsRequestSent,
        if (widget.status == 'incoming') loc.ncNoticeFriend,
        if (widget.status == 'blocked') loc.msgBlockedBanner,
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                details.join(' · '),
                style: context.appColors.typography.bodySub,
              ),
            ),
          ProfileActionBar(
            status: _relationship,
            access: widget.access,
            callable: _callable,
            busy: _busy,
            onAction: _command,
          ),
        ],
      );
    },
  );
}
