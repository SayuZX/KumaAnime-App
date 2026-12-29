import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/home/widgets/swipeable_conversation.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';

/// Destructive actions live in the context menu only, never on a swipe.
class InboxActions extends StatelessWidget {
  const InboxActions({
    super.key,
    required this.id,
    required this.unread,
    required this.pinned,
    required this.muted,
    required this.archived,
    required this.favorite,
    required this.onRead,
    required this.onPin,
    required this.onMute,
    required this.onArchive,
    required this.onDelete,
    required this.onFavorite,
    required this.builder,
    this.onSelect,
    this.onFolder,
    this.onBlock,
    this.onProfile,
    this.onClear,
    this.onReport,
    this.onNotifications,
    this.selecting = false,
  });

  final String id;
  final bool unread;
  final bool pinned;
  final bool muted;
  final bool archived;
  final bool favorite;
  final bool selecting;
  final VoidCallback onRead;
  final VoidCallback onPin;
  final VoidCallback onMute;
  final VoidCallback onArchive;
  final VoidCallback onDelete;
  final VoidCallback onFavorite;
  final VoidCallback? onFolder;
  final VoidCallback? onBlock;
  final VoidCallback? onProfile;
  final VoidCallback? onClear;
  final VoidCallback? onReport;
  final VoidCallback? onNotifications;
  final VoidCallback? onSelect;
  final Widget Function(ValueChanged<Offset> openMenu) builder;

  static Future<bool> confirmDelete(BuildContext context, {int count = 1}) {
    final loc = AppLocalizations.of(context);
    return AppDialog.confirm(
      context,
      title: loc.ncDeleteChat,
      body: count > 1
          ? loc.novaInboxDeleteMany(count)
          : loc.ncDeleteChatConfirm,
      confirmLabel: loc.ncDelete,
      cancelLabel: loc.ncCancel,
      danger: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (selecting) return builder((_) => onSelect!());
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final read = NChatSwipeAction(
      icon: unread ? AppIcons.tick02 : AppIcons.mailOpen01,
      label: unread ? loc.ncMarkRead : loc.ncMarkUnread,
      tint: colors.accent,
      onTap: onRead,
    );
    final pin = NChatSwipeAction(
      icon: pinned ? AppIcons.pinOff : AppIcons.pin,
      label: pinned ? loc.ncUnpin : loc.ncPin,
      tint: colors.accent,
      onTap: onPin,
    );
    final mute = NChatSwipeAction(
      icon: muted ? AppIcons.notification03 : AppIcons.notificationOff01,
      label: muted ? loc.ncUnmute : loc.ncMute,
      tint: colors.warning,
      onTap: onMute,
    );
    final archive = NChatSwipeAction(
      icon: AppIcons.archive,
      label: archived ? loc.ncUnarchive : loc.ncArchive,
      tint: colors.textSub,
      onTap: onArchive,
    );
    final delete = NChatSwipeAction(
      icon: AppIcons.delete02,
      label: loc.ncDelete,
      tint: colors.danger,
      onTap: () async {
        if (context.mounted && await confirmDelete(context) && context.mounted)
          onDelete();
      },
    );
    void openMenu(Offset position) {
      FocusScope.of(context).unfocus();
      NChatContextMenu.show(
        context,
        position: position,
        entries: [
          if (onProfile != null)
            NChatMenuEntry(
              icon: AppIcons.userCircle,
              label: loc.ncViewProfile,
              onTap: onProfile!,
            ),
          for (final action in [read, pin, mute, archive])
            NChatMenuEntry(
              icon: action.icon,
              label: action.label,
              onTap: action.onTap,
            ),
          NChatMenuEntry(
            icon: NovaIcons.favorite,
            label: favorite ? loc.novaInboxUnfavorite : loc.novaInboxFavorite,
            onTap: onFavorite,
          ),
          if (onSelect != null)
            NChatMenuEntry(
              icon: AppIcons.checkmarkCircle02,
              label: loc.ncSelect,
              onTap: onSelect!,
            ),
          if (onFolder != null)
            NChatMenuEntry(
              icon: AppIcons.folderAdd,
              label: loc.ncAddToFolder,
              chevron: true,
              onTap: onFolder!,
            ),
          if (onNotifications != null)
            NChatMenuEntry(
              icon: AppIcons.notification03,
              label: loc.nchatAccountNotifications,
              onTap: onNotifications!,
            ),
          if (onReport != null)
            NChatMenuEntry(
              icon: AppIcons.flag02,
              label: loc.msgReport,
              onTap: onReport!,
            ),
          if (onClear != null)
            NChatMenuEntry(
              icon: AppIcons.eraser,
              label: loc.ncClearHistory,
              destructive: true,
              onTap: () async {
                final ok = await AppDialog.confirm(
                  context,
                  title: loc.ncClearHistory,
                  body: loc.ncClearHistoryConfirm,
                  confirmLabel: loc.ncClearHistory,
                  cancelLabel: loc.ncCancel,
                  danger: true,
                );
                if (ok && context.mounted) onClear!();
              },
            ),
          if (onBlock != null)
            NChatMenuEntry(
              icon: AppIcons.userBlock01,
              label: loc.msgBlock,
              destructive: true,
              dividerAbove: true,
              onTap: () async {
                final ok = await AppDialog.confirm(
                  context,
                  title: loc.friendsBlockTitle,
                  body: loc.homeBlockPrompt,
                  confirmLabel: loc.msgBlock,
                  cancelLabel: loc.ncCancel,
                  danger: true,
                );
                if (ok && context.mounted) onBlock!();
              },
            ),
          NChatMenuEntry(
            icon: delete.icon,
            label: delete.label,
            destructive: true,
            dividerAbove: onBlock == null,
            onTap: delete.onTap,
          ),
        ],
      );
    }

    final settings = NChatSettings.instance;
    final actions = {
      'read': read,
      'archive': archive,
      'pin': pin,
      'mute': mute,
    };
    return SwipeableConversation(
      key: ValueKey(id),
      haptics: settings.flag('haptics'),
      actions: {
        SwipeSlot.start: actions[settings.text('swipeRight')] ?? read,
        SwipeSlot.startFull: actions[settings.text('swipeRightFull')] ?? pin,
        SwipeSlot.end: actions[settings.text('swipeLeft')] ?? archive,
        SwipeSlot.endFull: actions[settings.text('swipeLeftFull')] ?? mute,
      },
      child: builder(openMenu),
    );
  }
}
