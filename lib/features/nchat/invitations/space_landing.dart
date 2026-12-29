import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/invitations/invite_inbox.dart';
import 'package:kumaanime/features/nchat/invitations/space_link.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/chatDiscussion.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';

/// A cold-start link must use exactly the same account, chat policy and
/// username gates as the inbox. A token is never placed in a persisted route.
Future<void> openSpaceLink(BuildContext context, String link) async {
  if (SpaceLink.parse(link) == null) return;
  await NChatRoutes.push<void>(
    context,
    Scaffold(
      backgroundColor: context.appColors.background,
      body: AndroidMessagesPage(
        onBack: () => Navigator.of(context).maybePop(),
        workspaceBuilder: (_, uid) => _Landing(uid: uid, link: link),
      ),
    ),
  );
}

class _Landing extends StatefulWidget {
  const _Landing({required this.uid, required this.link});
  final String uid, link;

  @override
  State<_Landing> createState() => _LandingState();
}

class _LandingState extends State<_Landing> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    final chat = ChatService.instance;
    if (_failed) setState(() => _failed = false);
    final room = await chat.resolveInvite(widget.link);
    if (!mounted || chat.uid != widget.uid) return;
    if (room == null || ModalRoute.isCurrentOf(context) != true) {
      setState(() => _failed = true);
      return;
    }
    await openChatInvite(context, room);
    if (mounted && ModalRoute.isCurrentOf(context) == true)
      Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: FluentAppBar(title: invitationTitle(loc)),
      backgroundColor: context.appColors.background,
      body: Center(
        child: !_failed
            ? const AppLoading()
            : SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      loc.ncInviteInvalid,
                      textAlign: TextAlign.center,
                      style: context.appColors.typography.body,
                    ),
                    AppButton.text(label: loc.retry, onPressed: _resolve),
                  ],
                ),
              ),
      ),
    );
  }
}
