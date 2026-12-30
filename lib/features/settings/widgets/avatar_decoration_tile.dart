import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class AvatarDecorationTile extends StatelessWidget {
  const AvatarDecorationTile({super.key});

  @override
  Widget build(BuildContext context) {
    return FluentNavTile(
      icon: AppIcons.sparkles,
      title: AppLocalizations.of(context).epAvatarDecoration,
      onTap: () {
        FocusScope.of(context).unfocus();
        Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const EditProfilePage.appearance()),
        );
      },
    );
  }
}
