import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/workspacePanes.dart';
import 'package:kumaanime/ui/pages/messages/messagesUserProfile.dart';
import 'package:kumaanime/features/chat/inbox.dart';

class MessagesWorkspace extends StatelessWidget {
  const MessagesWorkspace({
    super.key,
    required this.uid,
    this.embedded = false,
    this.onBackToAnime,
  });

  final String uid;
  final bool embedded;
  final VoidCallback? onBackToAnime;

  void _back(BuildContext context) {
    FocusScope.of(context).unfocus();
    if (onBackToAnime != null) {
      onBackToAnime!();
    } else if (!embedded) {
      Navigator.maybePop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        child: InboxScreen(
          key: ValueKey(uid),
          uid: uid,
          onBack: onBackToAnime != null || !embedded
              ? () => _back(context)
              : null,
          support: ValueListenableBuilder(
            valueListenable: SocialService.instance.profileNotifier,
            builder: (context, profile, _) {
              final role = profile.role.trim().toLowerCase();
              final staff = role == 'founder' || role == 'moderator';
              return AppIconButton(
                tooltip: staff ? loc.ncSupport : loc.supportChatOpen,
                icon: AppIcons.customerSupport,
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  NChatRoutes.push<void>(
                    context,
                    staff
                        ? const NChatSupportInboxPage()
                        : const AndroidSupportPage(connectOnOpen: true),
                  );
                },
              );
            },
          ),
          workspaceBuilder: (controller, pane) =>
              ValueListenableBuilder<InboxRoom?>(
                valueListenable: controller.room,
                child: pane,
                builder: (context, selected, inbox) {
                  final active = selected?.conversation;
                  final peer = selected?.peer;
                  final direct = active?.kind == 'direct';
                  final showProfile = selected?.profile ?? false;
                  final close = controller.closeRoom;
                  return WorkspacePanes(
                    inbox: inbox!,
                    empty: Center(
                      child: SingleChildScrollView(
                        child: AndroidStateView(
                          compact: true,
                          kind: AndroidStateKind.noMessages,
                          title: loc.msgNoConversationSelected,
                          body: loc.msgNoConversationSelectedBody,
                          actionLabel: loc.msgNewChat,
                          onAction: controller.newMessage,
                        ),
                      ),
                    ),
                    onClose: close,
                    roomBuilder: active == null
                        ? null
                        : (split) => AndroidChatRoomPage(
                            key: ValueKey(active.id),
                            conversationId: active.id,
                            kind: nchatKindFrom(active.kind),
                            peerInfo: peer!,
                            embedded: split,
                            onClose: close,
                            onShowProfile: direct
                                ? controller.showProfile
                                : null,
                          ),
                    profile: showProfile && active != null
                        ? MessagesUserProfile(
                            key: ValueKey(active.id),
                            peerUid: active.otherParticipant(uid),
                            peerInfo: peer!,
                            embedded: true,
                            onClose: close,
                            onMessage: close,
                          )
                        : null,
                  );
                },
              ),
        ),
      ),
    );
  }
}
