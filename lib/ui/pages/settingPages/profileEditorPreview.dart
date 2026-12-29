import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:material_ui/material_ui.dart';

class ProfileEditorPreview extends StatelessWidget {
  const ProfileEditorPreview({
    super.key,
    required this.profile,
    required this.avatarTag,
    required this.selection,
    required this.onPhoto,
    required this.onBanner,
  });

  final UserProfile profile;
  final Object? avatarTag;
  final String Function(DecorationSlot) selection;
  final VoidCallback onPhoto, onBanner;

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    return AppSurface(
      radius: AppRadius.xl,
      child: ValueListenableBuilder<UserProfile>(
        valueListenable: social.profileNotifier,
        builder: (context, _, _) => NChatProfileHeader(
          uid: social.uid ?? '',
          document: social.accountDocument,
          profile: profile,
          heroTag: avatarTag,
          selection: selection,
          onPhoto: onPhoto,
          onBanner: onBanner,
        ),
      ),
    );
  }
}
