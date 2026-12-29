import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';

class AndroidUserProfilePage extends StatelessWidget {
  const AndroidUserProfilePage({
    super.key,
    required this.peerUid,
    required this.peerInfo,
    this.initialTab = ProfileTab.overview,
    this.heroTag,
    this.embedded = false,
    this.onClose,
    this.onMessage,
  });

  final String peerUid;
  final Map<String, String> peerInfo;
  final ProfileTab initialTab;
  final Object? heroTag;
  final bool embedded;
  final VoidCallback? onClose, onMessage;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: ProfileSurface(
        key: ValueKey(peerUid),
        uid: peerUid,
        heroTag: heroTag,
        initialTab: initialTab,
        fallbackName: peerInfo['nickname'],
        onMessage: onMessage,
        showBack: !embedded,
        onClose: onClose,
      ),
    );
  }
}
