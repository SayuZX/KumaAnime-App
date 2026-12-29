import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';

class MessagesUserProfile extends StatelessWidget {
  const MessagesUserProfile({
    super.key,
    required this.peerUid,
    required this.peerInfo,
    this.embedded = false,
    this.onClose,
    this.onMessage,
  });
  final String peerUid;
  final Map<String, String> peerInfo;
  final bool embedded;
  final VoidCallback? onClose, onMessage;

  @override
  Widget build(BuildContext context) => AndroidUserProfilePage(
    peerUid: peerUid,
    peerInfo: peerInfo,
    embedded: embedded,
    onClose: onClose,
    onMessage: onMessage,
  );
}
