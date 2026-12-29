import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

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
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: loc.msgViewProfile,
        showBack: !embedded,
        actions: [
          if (onClose != null)
            AppIconButton(
              icon: AppIcons.cancel01,
              tooltip: loc.spClose,
              onPressed: onClose,
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ProfileSurface(
              key: ValueKey(peerUid),
              uid: peerUid,
              heroTag: heroTag,
              initialTab: initialTab,
              fallbackName: peerInfo['nickname'],
              onMessage: onMessage,
            ),
          ),
        ),
      ),
    );
  }
}
