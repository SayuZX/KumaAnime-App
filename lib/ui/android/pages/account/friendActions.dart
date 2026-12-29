import 'package:kumaanime/core/monetization/novaFunctions.dart' show NovaMemberException;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

String friendshipFailure(AppLocalizations loc, Object? error) {
  if (error is NovaMemberException) {
    return switch (error.code) {
      'resource-exhausted' => loc.friendsCooldown,
      'already-exists' || 'failed-precondition' => loc.friendsChanged,
      'not-found' when error.message != 'unknown_endpoint' => loc.friendsUnavailable,
      'permission-denied' => loc.friendsUnavailable,
      'unauthenticated' => loc.friendsSignIn,
      _ => novaErrorText(loc, error, fallback: loc.friendsActionFailed),
    };
  }
  return error == null ? loc.friendsActionFailed : novaErrorText(loc, error, fallback: loc.spLoadFailed);
}

class ProfileFriendButton extends StatelessWidget {
  const ProfileFriendButton({
    super.key,
    required this.status,
    required this.busy,
    required this.onAction,
    required this.retry,
  });

  final String? status;
  final bool busy;
  final ValueChanged<FriendAction> onAction;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (label, icon, action) = switch (status) {
      'incoming' => (
        loc.friendsAccept,
        AppIcons.userCheck01,
        FriendAction.accept,
      ),
      'outgoing' => (loc.friendsCancel, AppIcons.cancel01, FriendAction.cancel),
      'accepted' => (
        loc.friendsRemove,
        AppIcons.userRemove01,
        FriendAction.remove,
      ),
      'blocked' => (loc.msgUnblock, AppIcons.userBlock01, FriendAction.unblock),
      'error' => (loc.retry, AppIcons.refresh, null),
      '' => (loc.ncAddFriend, AppIcons.userAdd01, FriendAction.send),
      _ => (loc.ncAddFriend, AppIcons.userAdd01, null),
    };
    return AppButton.primary(
      label: label,
      icon: icon,
      expand: true,
      loading: busy || status == null,
      onPressed: status == 'error'
          ? retry
          : action == null
          ? null
          : () => onAction(action),
    );
  }
}

Future<void> performFriendAction(
  BuildContext context,
  String peer,
  FriendAction action,
) async {
  final loc = AppLocalizations.of(context);
  final social = SocialService.instance;
  final owner = social.memberUid;
  if (owner == null || owner == peer) {
    AppNotification.warning(
      owner == null ? loc.friendsSignIn : loc.friendsUnavailable,
    );
    return;
  }
  final block = action == FriendAction.block;
  if (block || action == FriendAction.remove) {
    final confirmed = await AppDialog.confirm(
      context,
      title: block ? loc.friendsBlockTitle : loc.friendsRemoveTitle,
      body: block ? loc.friendsBlockBody : null,
      confirmLabel: block ? loc.msgBlock : loc.friendsRemove,
      cancelLabel: loc.msgCancel,
      danger: true,
    );
    if (!confirmed || !context.mounted || social.memberUid != owner) return;
  }
  try {
    if (block || action == FriendAction.unblock) {
      await ChatService.instance.blockUser(peer, block);
    } else {
      await social.changeFriendship(owner, peer, action);
    }
    if (social.memberUid != owner) return;
    AppNotification.success(switch (action) {
      FriendAction.send => loc.friendsRequestSent,
      FriendAction.accept => loc.friendsAccepted,
      FriendAction.decline => loc.friendsDeclined,
      FriendAction.cancel => loc.friendsCancelled,
      FriendAction.remove => loc.friendsRemoved,
      FriendAction.block => loc.friendsBlockedDone,
      FriendAction.unblock => loc.friendsUnblockedDone,
    });
  } on Exception catch (error) {
    Logs.app.log('[FRIENDS] ${action.name} failed: ${error.runtimeType}');
    if (social.memberUid == owner)
      AppNotification.error(friendshipFailure(loc, error));
  }
}
