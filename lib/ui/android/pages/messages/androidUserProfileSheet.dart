import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';

class AndroidUserProfileSheet extends StatelessWidget {
  const AndroidUserProfileSheet({
    super.key,
    required this.peerUid,
    required this.peerInfo,
  });
  final String peerUid;
  final Map<String, String> peerInfo;

  static Future<void> show(
    BuildContext context, {
    required String peerUid,
    required Map<String, String> peerInfo,
  }) async {
    final tab = await AppBottomSheet.show<ProfileTab>(
      context,
      scrollable: false,
      heightFactor: 1,
      padding: EdgeInsets.zero,
      child: AndroidUserProfileSheet(peerUid: peerUid, peerInfo: peerInfo),
    );
    if (tab != null && context.mounted) {
      await NChatRoutes.push<void>(
        context,
        AndroidUserProfilePage(
          peerUid: peerUid,
          peerInfo: peerInfo,
          initialTab: tab,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ProfileSurface(
    key: ValueKey(peerUid),
    uid: peerUid,
    fallbackName: peerInfo['nickname'],
    onExpand: (tab) => Navigator.pop(context, tab),
  );
}
