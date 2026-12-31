import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../controllers/settings.dart';
import '../navigation/catalog.dart' show ChatDecorationStrings;
import '../navigation/setting_anchor.dart';
import '../widgets/preference.dart';

import 'package:kumaanime/core/messages/emojiTextClassifier.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatFoldersPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

class NChatBehaviorPage extends StatelessWidget {
  const NChatBehaviorPage({super.key, this.room});
  final String? room;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final writing = {
      'sendOnEnter': l.nsSendOnEnter,
      'autoDraft': l.nsAutoDraft,
      'typing': l.nsTyping,
      'swipeReply': l.nsSwipeReply,
      'doubleTap': l.nsDoubleTap,
    };
    final media = {
      'autoVoice': l.nsAutoVoice,
      'autoGif': l.nsAutoGif,
      'animateStickers': l.nsAnimateStickers,
      'linkPreview': l.nsLinkPreview,
    };
    final inbox = {
      'showUnread': l.nsShowUnread,
      'showNameplatesInChat': l.chatNameplates,
      'keepArchived': l.nsKeepArchived,
    };
    final swipe = {
      'swipeRight': l.nsSwipeRight,
      'swipeRightFull': l.nsSwipeRightFull,
      'swipeLeft': l.nsSwipeLeft,
      'swipeLeftFull': l.nsSwipeLeftFull,
    };
    final options = {
      'read': l.nsReadToggle,
      'pin': l.ncPin,
      'archive': l.ncArchive,
      'mute': l.ncMute,
    };
    final settings = NChatSettings.instance;
    return SettingsPanel(
      title: l.nsChat,
      room: room,
      keys: [
        ...writing.keys,
        ...media.keys,
        ...inbox.keys,
        ...swipe.keys,
        'quickReaction',
      ],
      children: [
        NChatSettingsSection(
          label: l.nsCompose,
          children: [
            ...switches(writing, room: room),
            SettingsAnchor(
              id: 'quickReaction',
              child: ValueListenableBuilder<int>(
                valueListenable: settings.changes('quickReaction'),
                builder: (context, _, _) {
                  final emoji = settings.text('quickReaction', room: room);
                  return NChatSettingsRow(
                    label: l.nsQuickReaction,
                    value: emoji,
                    onTap: () async {
                      final owner = settings.owner;
                      final raw = await AppDialog.input(
                        context,
                        title: l.nsQuickReaction,
                        hint: l.nsOneEmoji,
                        initial: emoji,
                        confirmLabel: l.ncSave,
                      );
                      if (raw == null || !context.mounted || owner != settings.owner) return;
                      if (emojiTextPresentation(raw) !=
                              EmojiTextPresentation.single ||
                          raw.trim().runes.length > 32) {
                        AppNotification.warning(l.nsOneEmoji);
                        return;
                      }
                      await applySettings(context, {
                        'quickReaction': raw.trim(),
                      }, room: room);
                    },
                  );
                },
              ),
            ),
          ],
        ),
        NChatSettingsSection(
          label: l.nsMedia,
          children: switches(media, room: room),
        ),
        if (room == null) ...[
          NChatSettingsSection(
            label: l.ncTabChats,
            children: [
              ...switches(inbox),
              if (ChatService.instance.available)
                NChatSettingsRow(
                  label: l.nsChatFolders,
                  icon: AppIcons.folder01,
                  onTap: () => NChatRoutes.push<void>(
                    context,
                    const AndroidChatFoldersPage(),
                  ),
                ),
            ],
          ),
          NChatSettingsSection(
            label: l.nsSwipeGroup,
            children: [
              for (final action in swipe.entries)
                Preference(action.key, action.value, options: options),
            ],
          ),
        ],
      ],
    );
  }
}
