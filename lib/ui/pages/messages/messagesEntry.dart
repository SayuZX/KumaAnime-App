import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatFontScope.dart';
import 'package:kumaanime/ui/pages/messages/messagesWorkspace.dart';

class MessagesEntry extends StatelessWidget {
  const MessagesEntry({super.key, this.embedded = false, this.onBackToAnime});

  final bool embedded;
  final VoidCallback? onBackToAnime;

  @override
  Widget build(BuildContext context) {
    void goBack() {
      if (onBackToAnime != null) {
        onBackToAnime!();
      } else if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    }

    return NChatFontScope(
      child: AndroidMessagesPage(
        onBack: goBack,
        workspaceBuilder: (context, uid) => MessagesWorkspace(
          uid: uid,
          embedded: embedded,
          onBackToAnime: goBack,
        ),
      ),
    );
  }
}
